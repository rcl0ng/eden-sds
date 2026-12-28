/** @file sds.cpp Dual-screen session routing for a single desktop. */
#include <vector>
#include <atomic>
#include <chrono>
#include <windows.h>
#include <winioctl.h>
#include <initguid.h>
#include <sudovda/sudovda.h>
#include <thread>
#include <mutex>
#include <fstream>
#include <cstdio>
#include "sds.h"
#include "input.h"
#include "sds_routes.h"
#include "sds_geometry.h"
namespace sds {
  using namespace SUDOVDA;
  thread_local int player=0;
  namespace {
    std::mutex guard;
    std::mutex topology;
    VIRTUAL_DISPLAY_ADD_OUT ownedIds[2]{};
    bool resolvePair(const VIRTUAL_DISPLAY_ADD_OUT (&ids)[2]);
    HANDLE dev=INVALID_HANDLE_VALUE;
    std::string monitors[2];
    SeatLedger seats;
    std::atomic<std::uint64_t> placement_revision{0};
    bool created[2]{};
    GUID guids[2]={{0xc9264b3a,0x26c7,0x4832,{0x87,0x32,0xd6,0xe6,0x26,0x85,0x11,1}},
                   {0xc9264b3b,0x26c7,0x4832,{0x87,0x32,0xd6,0xe6,0x26,0x85,0x11,2}}};
    std::jthread watchdog;
    /// Persist diagnostics separately from pairing and application state.
    void log(const std::string &s){
      std::cout<<"[SDS] "<<s<<std::endl;
      std::ofstream("config/sds.log",std::ios::app)<<GetTickCount64()<<" "<<s<<"\n";
    }
    // The host already knows both SudoVDA names. Do not rely on a watcher
    // polling marker files for the location of the EmulationStation menu.
    std::jthread placement;
    struct Targets {
      std::wstring name[2];
      RECT bounds[2]{};
      bool found[2]{};
    };
    BOOL CALLBACK monitor_cb(HMONITOR mon,HDC,LPRECT,LPARAM arg){
      auto &t=*reinterpret_cast<Targets*>(arg);
      MONITORINFOEXW m{}; m.cbSize=sizeof(m);
      if(GetMonitorInfoW(mon,&m)){
        for(int i=0;i<2;i++)if(t.name[i]==m.szDevice){
          t.bounds[i]=m.rcMonitor;
          t.found[i]=true;
        }
      }
      return TRUE;
    }
    int roleFor(const std::wstring &path,const std::wstring &base){
      if(path.size()<=base.size()||_wcsnicmp(path.c_str(),base.c_str(),base.size()))return -1;
      const auto *relative=path.c_str()+base.size();
      auto leaf=wcsrchr(relative,L'\\');
      if(!_wcsicmp(leaf?leaf+1:relative,L"emulationstation.exe"))return 0;
      return installedRole(relative);
    }
    struct Windows {
      const std::wstring &base;
      HWND handles[3]{};
      DWORD ids[3]{};
      long long area[3]{};
    };
    BOOL CALLBACK window_cb(HWND h,LPARAM arg){
      if(!IsWindowVisible(h)||GetWindow(h,GW_OWNER))return TRUE;
      wchar_t cls[64]{};
      if(GetClassNameW(h,cls,64)&&!wcscmp(cls,L"#32770"))return TRUE;
      RECT c{};
      if(!GetClientRect(h,&c)||c.right<100||c.bottom<80)return TRUE;
      DWORD pid=0;GetWindowThreadProcessId(h,&pid);
      HANDLE proc=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid);
      if(!proc)return TRUE;
      wchar_t buf[2048]; DWORD count=2048;
      bool ok=QueryFullProcessImageNameW(proc,0,buf,&count)!=0;
      CloseHandle(proc);
      if(!ok)return TRUE;
      auto &w=*reinterpret_cast<Windows*>(arg);
      int k=roleFor(std::wstring(buf,count),w.base);
      long long size=1LL*c.right*c.bottom;
      if(k>=0 && (!k||playerProcess(k,pid)) && size>w.area[k]){
        w.handles[k]=h;w.ids[k]=pid;w.area[k]=size;
      }
      return TRUE;
    }
    std::string describe(const RECT &r){
      return std::to_string(r.left)+","+std::to_string(r.top)+" "+std::to_string(r.right-r.left)+"x"+std::to_string(r.bottom-r.top);
    }
    bool clientRect(HWND h,RECT &r){
      POINT p{};
      if(!GetClientRect(h,&r)||!ClientToScreen(h,&p))return false;
      OffsetRect(&r,p.x,p.y);return true;
    }
    void placeLoop(std::stop_token stop){
      SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
      wchar_t file[2048];DWORD n=GetModuleFileNameW(nullptr,file,2048);
      if(!n||n>=2048)return;
      std::wstring base(file,n);
      auto a=base.find_last_of(L'\\');
      if(a==std::wstring::npos||a==0)return;
      auto b=base.find_last_of(L'\\',a-1);
      if(b==std::wstring::npos||b<3)return;
      base.resize(b+1);
      log("Native placement active");
      HWND prev[3]{};int tries[3]{};
      std::chrono::steady_clock::time_point nextTry[3]{};
      auto revision=placement_revision.load();
      std::string status[3],last;
      ULONGLONG nextTopology=0;bool wasGame=false,returnFocus=false;ULONGLONG returnAfter=0;
      auto report=[&](const std::string &msg){if(last!=msg){log(msg);last=msg;}};
      for(;!stop.stop_requested();Sleep(350)){
        auto latest=placement_revision.load();
        if(revision!=latest){revision=latest;for(int k=0;k<3;k++){prev[k]=nullptr;tries[k]=0;status[k].clear();nextTry[k]={};}log("Placement refreshed epoch="+std::to_string(revision));}
        if(GetTickCount64()>=nextTopology){
          if(!resolvePair(ownedIds))report("Display recovery pending: owned SDS targets unavailable; physical clone group retained");
          nextTopology=GetTickCount64()+2000;
        }
        Targets t{};
        {std::lock_guard routeLock(topology);for(int i=0;i<2;i++)t.name[i]=std::wstring(monitors[i].begin(),monitors[i].end());}
        EnumDisplayMonitors(nullptr,nullptr,monitor_cb,reinterpret_cast<LPARAM>(&t));
        RECT overlap{};
        if(!t.found[0]||!t.found[1]||IntersectRect(&overlap,&t.bounds[0],&t.bounds[1])){
          report("Waiting for two distinct SDS monitors");continue;
        }
        Windows w{base};
        EnumWindows(window_cb,reinterpret_cast<LPARAM>(&w));
        bool game=w.handles[1]||w.handles[2];
        if(wasGame&&!game){input::frontend_handoff();returnFocus=true;returnAfter=GetTickCount64()+400;log("Game exit: retaining devices and session; frontend reacquisition pending");}
        wasGame=game;
        if(returnFocus&&!game&&w.handles[0]&&GetTickCount64()>=returnAfter){
          returnFocus=false;HWND h=w.handles[0];DWORD_PTR response=0;
          // Respect intentional focus on another desktop app. Do not steal it back.
          if(GetForegroundWindow()==h&&SendMessageTimeoutW(h,WM_NULL,0,0,SMTO_ABORTIFHUNG|SMTO_BLOCK,100,&response)){
            SendMessageTimeoutW(h,WM_ACTIVATEAPP,TRUE,0,SMTO_ABORTIFHUNG|SMTO_BLOCK,100,&response);
            SendMessageTimeoutW(h,WM_SETFOCUS,0,0,SMTO_ABORTIFHUNG|SMTO_BLOCK,100,&response);
            log("Frontend handoff: RetroBat already foreground; activation refreshed, pads retained");
          }else log("Frontend handoff: desktop focus retained; click RetroBat when ready");
        }
        report("P1 "+describe(t.bounds[0])+" P2 "+describe(t.bounds[1])+
          (game?" game active":w.handles[0]?" menu detected":" waiting for Link EmulationStation"));
        for(int k=0;k<3;k++){
          HWND h=w.handles[k];
          if(!h||(!k&&game)){prev[k]=nullptr;continue;}
          DWORD pid=0;GetWindowThreadProcessId(h,&pid);
          if(!pid||pid!=w.ids[k])continue;
          bool fresh=h!=prev[k];
          if(fresh){prev[k]=h;tries[k]=0;status[k].clear();nextTry[k]={};}
          const RECT &r=t.bounds[k==2?1:0];
          RECT cur{};
          if(!clientRect(h,cur))continue;
          std::string label=(k?"Game P"+std::to_string(k):"EmulationStation P1")+std::string(" PID ")+std::to_string(pid);
          std::string s=label+" client "+describe(cur)+(EqualRect(&cur,&r)?" matched":" target "+describe(r));
          if(status[k]!=s){log(s);status[k]=s;}
          if(EqualRect(&cur,&r)&&!fresh){tries[k]=0;continue;}
          // Loading frontends can be unresponsive longer than the former 18-try limit.
          auto now=std::chrono::steady_clock::now();
          if(IsHungAppWindow(h)||now<nextTry[k])continue;
          DWORD_PTR responsive=0;
          if(!SendMessageTimeoutW(h,WM_NULL,0,0,SMTO_ABORTIFHUNG|SMTO_BLOCK,100,&responsive)){nextTry[k]=now+std::chrono::milliseconds(1500);continue;}
          ++tries[k];nextTry[k]=now+std::chrono::milliseconds(tries[k]>6?1500:350);
          if(IsZoomed(h)||IsIconic(h)){ShowWindowAsync(h,SW_RESTORE);continue;}
          LONG style=GetWindowLongW(h,GWL_STYLE);
          LONG desired=(style&~WS_OVERLAPPEDWINDOW)|WS_POPUP;
          if(style!=desired){
            SetLastError(0);
            if(!SetWindowLongW(h,GWL_STYLE,desired)&&GetLastError()){
              log(label+" style error "+std::to_string(GetLastError()));continue;
            }
          }
          int x=r.left,y=r.top,width=r.right-x,height=r.bottom-y;
          RECT outer{};
          if(!fresh&&style==desired&&GetWindowRect(h,&outer)){
            const int dx=cur.left-outer.left,dy=cur.top-outer.top;
            const int dw=outer.right-cur.right+dx,dh=outer.bottom-cur.bottom+dy;
            if(abs(dx)<128&&abs(dy)<128&&abs(dw)<128&&abs(dh)<128){
              x-=dx;y-=dy;width+=dw;height+=dh;
            }
          }
          if(!SetWindowPos(h,HWND_TOP,x,y,width,height,SWP_ASYNCWINDOWPOS|SWP_FRAMECHANGED|SWP_SHOWWINDOW|(k?SWP_NOACTIVATE:0))){
            log(label+" move error "+std::to_string(GetLastError()));
          }
          if(!k&&tries[k]<=2&&(GetForegroundWindow()==h||GetForegroundWindow()==nullptr))SetForegroundWindow(h);
        }
      }
    }
    // Add only the target created by this session. Keep existing clone groups and modes.
    bool extendOwned(const VIRTUAL_DISPLAY_ADD_OUT &added,const std::string &label,bool reposition=false){
      UINT32 pc=0,mc=0;
      if(GetDisplayConfigBufferSizes(QDC_ALL_PATHS,&pc,&mc)||!pc)return false;
      std::vector<DISPLAYCONFIG_PATH_INFO> all(pc),active;
      std::vector<DISPLAYCONFIG_MODE_INFO> modes(mc);
      if(QueryDisplayConfig(QDC_ALL_PATHS,&pc,all.data(),&mc,modes.data(),nullptr))return false;
      all.resize(pc);modes.resize(mc);
      auto same=[](const LUID &a,const LUID &b){return a.HighPart==b.HighPart&&a.LowPart==b.LowPart;};
      auto owned=[&](const auto& p){return p.targetInfo.id==added.TargetId&&same(p.targetInfo.adapterId,added.AdapterLuid);};
      LONG right=0,y=0;bool physical=false;
      auto ours=[&](const auto& p){for(int n=0;n<2;n++)if(created[n]&&p.targetInfo.id==ownedIds[n].TargetId&&same(p.targetInfo.adapterId,ownedIds[n].AdapterLuid))return true;return false;};
      for(auto p:all)if(p.flags&DISPLAYCONFIG_PATH_ACTIVE){
        if(owned(p)){
          bool shared=false;
          for(auto &q:all)if((q.flags&DISPLAYCONFIG_PATH_ACTIVE)&&!owned(q)&&p.sourceInfo.id==q.sourceInfo.id&&same(p.sourceInfo.adapterId,q.sourceInfo.adapterId))shared=true;
          // Always validate/rebuild an owned route when recovery requests it.
          continue;
        }
        if(p.sourceInfo.modeInfoIdx>=mc)return false;
        auto &m=modes[p.sourceInfo.modeInfoIdx];
        if(m.infoType!=DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE)return false;
        LONG x=m.sourceMode.position.x+(LONG)m.sourceMode.width;
        if(!ours(p)&&(!physical||x>right)){right=x;y=m.sourceMode.position.y;physical=true;}
        active.push_back(p);
      }
      if(active.empty()||!physical)return false;
      int seat=0;for(int n=0;n<2;n++)if(created[n]&&added.TargetId==ownedIds[n].TargetId&&same(added.AdapterLuid,ownedIds[n].AdapterLuid))seat=n+1;
      if(!seat)return false;
      auto desired=display_rect(right,y,seat);right=desired.left;y=desired.top;
      // Carry only referenced modes, preserving shared source indices for unrelated clones.
      std::vector<UINT32> map(mc,DISPLAYCONFIG_PATH_MODE_IDX_INVALID);
      std::vector<DISPLAYCONFIG_MODE_INFO> compact;
      auto keep=[&](UINT32 &idx){
        if(idx==DISPLAYCONFIG_PATH_MODE_IDX_INVALID)return true;
        if(idx>=mc)return false;
        if(map[idx]==DISPLAYCONFIG_PATH_MODE_IDX_INVALID){map[idx]=(UINT32)compact.size();compact.push_back(modes[idx]);}
        idx=map[idx];return true;
      };
      for(auto &q:active)if(!keep(q.sourceInfo.modeInfoIdx)||!keep(q.targetInfo.modeInfoIdx))return false;
      modes.swap(compact);mc=(UINT32)modes.size();
      LONG error=ERROR_NOT_FOUND;
      for(auto p:all){
        if(!owned(p)||!p.targetInfo.targetAvailable)continue;
        bool used=false;
        for(const auto& q:active)if(q.sourceInfo.id==p.sourceInfo.id&&same(q.sourceInfo.adapterId,p.sourceInfo.adapterId))used=true;
        if(used)continue;
        DISPLAYCONFIG_MODE_INFO mode{};
        mode.infoType=DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE;
        mode.id=p.sourceInfo.id;mode.adapterId=p.sourceInfo.adapterId;
        mode.sourceMode.width=display_width;mode.sourceMode.height=display_height;
        mode.sourceMode.pixelFormat=DISPLAYCONFIG_PIXELFORMAT_32BPP;
        mode.sourceMode.position={right,y};
        p.flags=DISPLAYCONFIG_PATH_ACTIVE;
        p.sourceInfo.modeInfoIdx=mc;
        p.targetInfo.modeInfoIdx=DISPLAYCONFIG_PATH_MODE_IDX_INVALID;
        p.targetInfo.rotation=DISPLAYCONFIG_ROTATION_IDENTITY;
        p.targetInfo.scaling=DISPLAYCONFIG_SCALING_PREFERRED;
        p.targetInfo.refreshRate={0,0};
        p.targetInfo.scanLineOrdering=DISPLAYCONFIG_SCANLINE_ORDERING_UNSPECIFIED;
        modes.push_back(mode);active.push_back(p);
        auto set=[&](UINT32 action){return SetDisplayConfig((UINT32)active.size(),active.data(),(UINT32)modes.size(),modes.data(),SDC_USE_SUPPLIED_DISPLAY_CONFIG|action);};
        error=set(SDC_VALIDATE);
        if(!error){
          error=set(SDC_APPLY);
          log(label+" temporary extend result "+std::to_string(error));
          return !error;
        }
        active.pop_back();modes.pop_back();
      }
      log(label+" inactive target, no validated free route (Windows "+std::to_string(error)+")");
      return false;
    }
    // Require three consecutive complete, non-overlapping, independent routes.
    struct StablePair {
      std::string previous;
      int count=0;
      bool accept(const std::string &state,bool independent){
        if(!independent){count=0;previous.clear();return false;}
        count=state==previous?count+1:1;previous=state;
        return count>=3;
      }
    };
    bool resolvePair(const VIRTUAL_DISPLAY_ADD_OUT (&ids)[2]){
      // Separate from the lifecycle/seat lock: shutdown can join placement safely.
      std::lock_guard routeLock(topology);
      StablePair stable;
      static std::string last;
      for(int k=0;k<70;k++,Sleep(80)){
        UINT32 pc=0,mc=0;
        if(GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS,&pc,&mc)||!pc){monitors[0].clear();monitors[1].clear();std::remove("config/screens.txt");stable={};continue;}
        std::vector<DISPLAYCONFIG_PATH_INFO> paths(pc);
        std::vector<DISPLAYCONFIG_MODE_INFO> modes(mc);
        if(QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS,&pc,paths.data(),&mc,modes.data(),nullptr)){monitors[0].clear();monitors[1].clear();std::remove("config/screens.txt");stable={};continue;}
        paths.resize(pc);
        auto same=[](LUID a,LUID b){return a.HighPart==b.HighPart&&a.LowPart==b.LowPart;};
        bool found[2]{},shared[2]{};
        std::string names[2],state;
        RECT bounds[2]{},common{};
        for(int i=0;i<2;i++){
          state+=" P"+std::to_string(i+1)+" target="+std::to_string(ids[i].TargetId);
          for(auto &p:paths){
            if(!same(p.targetInfo.adapterId,ids[i].AdapterLuid)||p.targetInfo.id!=ids[i].TargetId)continue;
            const auto &s=p.sourceInfo;
            for(auto &q:paths)if(&q!=&p&&s.id==q.sourceInfo.id&&same(s.adapterId,q.sourceInfo.adapterId))shared[i]=true;
            DISPLAYCONFIG_SOURCE_DEVICE_NAME d{};
            d.header.type=DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;d.header.size=sizeof(d);
            d.header.adapterId=s.adapterId;d.header.id=s.id;
            if(s.modeInfoIdx>=mc||DisplayConfigGetDeviceInfo(&d.header)||!d.viewGdiDeviceName[0])break;
            auto &mode=modes[s.modeInfoIdx];
            if(mode.infoType!=DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE)break;
            auto &m=mode.sourceMode;
            bounds[i]={m.position.x,m.position.y,m.position.x+(LONG)m.width,m.position.y+(LONG)m.height};
            names[i].assign(d.viewGdiDeviceName,d.viewGdiDeviceName+wcslen(d.viewGdiDeviceName));
            state+=" source="+std::to_string(s.id)+" "+names[i]+" "+describe(bounds[i])+(shared[i]?" shared":"");
            found[i]=true;
            break;
          }
          if(!found[i])state+=" inactive";
        }
        if(last!=state){log("Pair check"+state);last=state;}
        LONG physicalRight=0,physicalY=0;bool physicalFound=false;
        for(const auto &p:paths){
          bool our=false;for(int n=0;n<2;n++)if(same(p.targetInfo.adapterId,ids[n].AdapterLuid)&&p.targetInfo.id==ids[n].TargetId)our=true;
          if(our||p.sourceInfo.modeInfoIdx>=mc)continue;
          auto &m=modes[p.sourceInfo.modeInfoIdx];if(m.infoType!=DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE)continue;
          LONG edge=m.sourceMode.position.x+(LONG)m.sourceMode.width;
          if(!physicalFound||edge>physicalRight){physicalFound=true;physicalRight=edge;physicalY=m.sourceMode.position.y;}
        }
        bool geometry[2]={physicalFound&&display_matches(bounds[0],physicalRight,physicalY,1),physicalFound&&display_matches(bounds[1],physicalRight,physicalY,2)};
        bool ok=found[0]&&found[1]&&!shared[0]&&!shared[1]&&geometry[0]&&geometry[1]&&names[0]!=names[1]&&!IntersectRect(&common,&bounds[0],&bounds[1]);
        if(stable.accept(state,ok)){
          bool changed=monitors[0]!=names[0]||monitors[1]!=names[1];
          if(changed){
            std::ofstream out("config/screens.txt.next");out<<names[0]<<"\n"<<names[1]<<"\n";out.close();
            if(!out||!MoveFileExW(L"config/screens.txt.next",L"config/screens.txt",MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)){log("Display routing file publication failed");return false;}
            monitors[0]=names[0];monitors[1]=names[1];
            log("Stable pair recovered; existing physical clones preserved"+state);
          }
          return true;
        }
        if(!ok){monitors[0].clear();monitors[1].clear();std::remove("config/screens.txt");}
        if(!ok&&(k==9||k==27||k==46)){
          int i=!found[0]?0:!found[1]?1:shared[1]?1:shared[0]?0:!geometry[0]?0:!geometry[1]?1:IntersectRect(&common,&bounds[0],&bounds[1])?1:-1;
          if(i>=0)extendOwned(ids[i],i?"SDS P2":"SDS P1",found[0]&&found[1]&&!shared[0]&&!shared[1]);
        }
      }
      return false;
    }
    /// Dispose resources under the routing lock.
    void closePair(){
      placement.request_stop();
      if(placement.joinable())placement.join();
      watchdog.request_stop();
      if(watchdog.joinable()) watchdog.join();
      for(int i=0;i<2;i++){
        if(created[i]) log("P"+std::to_string(i+1)+(RemoveVirtualDisplay(dev,guids[i])?" removal accepted":" removal failed"));
        created[i]=false;
        {std::lock_guard routeLock(topology);monitors[i].clear();ownedIds[i]={};}
      }
      if(dev!=INVALID_HANDLE_VALUE) CloseHandle(dev);
      dev=INVALID_HANDLE_VALUE;
      std::remove("config/screens.txt");
    }
  }
  bool prepare(){
    std::lock_guard lock(guard);
    if(created[0]&&created[1]) return resolvePair(ownedIds);
    log("Arcade6 preparing coordinated 1920x1080 virtual displays; physical clone paths retained");
    dev=OpenDevice(&SUVDA_INTERFACE_GUID);
    if(dev==INVALID_HANDLE_VALUE || !CheckProtocolCompatible(dev)){
      log("Compatible SudoVDA driver unavailable. No physical monitor fallback.");closePair();return false;
    }
    VIRTUAL_DISPLAY_GET_WATCHDOG_OUT w{};
    if(!GetWatchdogTimeout(dev,w)){closePair();return false;}
    watchdog=std::jthread([](std::stop_token stop){while(!stop.stop_requested()){PingDriver(dev);Sleep(250);}});
    for(auto &id:ownedIds)id={};
    auto &ids=ownedIds;
    for(int i=0;i<2;i++){
      auto &out=ids[i];
      const char *name=i?"SDS P2":"SDS P1";
      if(!(created[i]=AddVirtualDisplay(dev,display_width,display_height,60000,guids[i],name,i?"SDS002":"SDS001",out))){
        log("Cannot create "+std::string(name));closePair();return false;
      }
      if(!i)Sleep(150);
    }
    if(!resolvePair(ids)){log("No stable independent SDS pair, releasing both");closePair();return false;}
    placement=std::jthread(placeLoop);
    return true;
  }
  void cleanup(){std::lock_guard lock(guard);closePair();}
  std::string monitor(int n){std::lock_guard lock(topology);return n>=1&&n<=2&&!monitors[n-1].empty()?monitors[n-1]:"SDS-DISPLAY-UNAVAILABLE-P"+std::to_string(n);}
  void fresh(){
    std::lock_guard lock(guard);seats.fresh();placement_revision=seats.epoch();
    for(int n:{1,2})for(auto suffix:{".online",".pid",".audio.pid",".native.active"})std::remove(("config/p"+std::to_string(n)+suffix).c_str());
    log("Fresh session epoch="+std::to_string(seats.epoch())+" starter will be P1; display/audio/pad roles reset");
  }
  void end(const char* reason){
    std::lock_guard lock(guard);seats.end();placement_revision=seats.epoch();
    for(int n:{1,2})for(auto suffix:{".online",".pid",".audio.pid",".native.active"})std::remove(("config/p"+std::to_string(n)+suffix).c_str());
    log("Session ended epoch="+std::to_string(seats.epoch())+" reason="+reason+"; prior client reservations cleared");
  }
  bool reserve(std::uint32_t request,const std::string& identity){
    std::lock_guard lock(guard);auto lease=seats.reserve(request,identity);
    if(!lease){log("Seat reservation denied request="+std::to_string(request));return false;}
    log("Seat reserved epoch="+std::to_string(lease.epoch)+" request="+std::to_string(request)+" P"+std::to_string(lease.seat)+" display="+monitor(lease.seat)+" audio="+std::to_string(lease.seat)+" logical-pad="+std::to_string(lease.seat-1));return true;
  }
  SeatLease claim(std::uint32_t request){
    std::lock_guard lock(guard);auto lease=seats.claim(request);
    if(!lease){log("Stale or duplicate stream rejected request="+std::to_string(request));return {};}
    log("P"+std::to_string(lease.seat)+" connected epoch="+std::to_string(lease.epoch)+" request="+std::to_string(request));
    std::ofstream("config/p"+std::to_string(lease.seat)+".online")<<"1";return lease;
  }
  void release(SeatLease lease){
    std::lock_guard lock(guard);
    if(seats.release(lease)){
      std::remove(("config/p"+std::to_string(lease.seat)+".online").c_str());
      log("P"+std::to_string(lease.seat)+" disconnected epoch="+std::to_string(lease.epoch)+"; seat retained for Resume");
    }else log("Ignored late disconnect from prior epoch="+std::to_string(lease.epoch));
  }
}

