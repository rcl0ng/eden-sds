"""Apply this update after the Arcade6 sources have been copied into the build tree."""
from pathlib import Path

def replace(s, before, after, n=1):
    if s.count(before) != n:
        raise ValueError(f"Expected {n} occurrence(s) of {before[:100]!r}; found {s.count(before)}")
    return s.replace(before, after)

def edit(name, transform):
    p = Path("multi/src") / name
    p.write_text(transform(p.read_text()), encoding="utf-8")

def geometry(s):
    return replace(s, "inline RECT display_rect", """struct DisplaySize {
  LONG width=display_width, height=display_height;
  bool operator==(const DisplaySize&) const = default;
};
inline DisplaySize client_size(int width,int height) {
  if(width<640||height<360||width>7680||height>4320||
     (width%2)||(height%2)||1LL*width*height>7680LL*4320)
    return {};
  return {width,height};
}
inline RECT sized_rect(LONG x,LONG y,DisplaySize mode) {
  return {x,y,x+mode.width,y+mode.height};
}
inline bool size_matches(const RECT& r,DisplaySize mode) {
  return r.right-r.left==mode.width && r.bottom-r.top==mode.height;
}
inline RECT display_rect""")

def ledger(s):
    return replace(s, " std::uint64_t epoch()const", " bool online(int seat)const{return seat>=1&&seat<=2&&seats[seat-1].online;}\n std::uint64_t epoch()const")

def header(s):
    s=replace(s, "const std::string& identity);", "const std::string& identity,int width,int height);")
    return replace(s, "SeatLease claim(std::uint32_t request);", "SeatLease claim(std::uint32_t request,int width,int height);")

def screens(s):
    s=replace(s, "    std::string monitors[2];", """    std::string monitors[2];
    DisplaySize modesWanted[2]{};
    std::string resolutionFallback[2];""")
    s=replace(s, "const std::string &label,bool reposition=false)", "const std::string &label)")
    start=s.index("      LONG right=0,y=0;bool physical=false;")
    stop=s.index("      // Carry only referenced modes",start)
    s=s[:start]+"""      LONG right=0,y=0;bool found=false;
      int seat=0;
      for(int n=0;n<2;n++)if(created[n]&&added.TargetId==ownedIds[n].TargetId&&same(added.AdapterLuid,ownedIds[n].AdapterLuid))seat=n+1;
      if(!seat)return false;
      RECT current{};bool haveCurrent=false;std::vector<RECT> occupied;
      for(auto p:all)if(p.flags&DISPLAYCONFIG_PATH_ACTIVE){
        if(p.sourceInfo.modeInfoIdx>=mc)return false;
        const auto& m=modes[p.sourceInfo.modeInfoIdx];
        if(m.infoType!=DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE)return false;
        const auto& source=m.sourceMode;
        RECT bounds{source.position.x,source.position.y,source.position.x+(LONG)source.width,source.position.y+(LONG)source.height};
        if(owned(p)){current=bounds;haveCurrent=true;continue;}
        if(!found||bounds.right>right){right=bounds.right;y=bounds.top;found=true;}
        occupied.push_back(bounds);
        active.push_back(p);
      }
      if(active.empty()||!found)return false;
      const auto requested=modesWanted[seat-1];
      auto desired=haveCurrent?sized_rect(current.left,current.top,requested):sized_rect(right,y,requested);
      for(const auto& used:occupied){
        RECT overlap{};
        if(IntersectRect(&overlap,&desired,&used)){desired=sized_rect(right,y,requested);break;}
      }
      right=desired.left;y=desired.top;
"""+s[stop:]
    s=replace(s,"mode.sourceMode.width=display_width;mode.sourceMode.height=display_height;","mode.sourceMode.width=requested.width;mode.sourceMode.height=requested.height;")
    s=replace(s,"      StablePair stable;","""      StablePair stable;
      std::string lastPhysical;
      ULONGLONG stableSince=0,lastAttempt[2]{};""")
    start=s.index("        LONG physicalRight=0,physicalY=0;bool physicalFound=false;")
    stop=s.index("        if(stable.accept",start)
    s=s[:start]+"""        std::vector<std::string> physical;
        bool overlapsPhysical[2]{};
        for(const auto &p:paths){
          bool our=false;for(int n=0;n<2;n++)if(same(p.targetInfo.adapterId,ids[n].AdapterLuid)&&p.targetInfo.id==ids[n].TargetId)our=true;
          if(our||p.sourceInfo.modeInfoIdx>=mc)continue;
          const auto &m=modes[p.sourceInfo.modeInfoIdx];if(m.infoType!=DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE)continue;
          const auto &v=m.sourceMode;
          RECT boundsPhysical{v.position.x,v.position.y,v.position.x+(LONG)v.width,v.position.y+(LONG)v.height};
          for(int i=0;i<2;i++)if(found[i]&&IntersectRect(&common,&bounds[i],&boundsPhysical))overlapsPhysical[i]=true;
          physical.push_back(std::to_string(p.targetInfo.adapterId.HighPart)+":"+std::to_string(p.targetInfo.adapterId.LowPart)+":"+
            std::to_string(p.targetInfo.id)+":"+std::to_string(p.sourceInfo.id)+":"+describe(boundsPhysical)+":"+
            std::to_string(p.targetInfo.rotation)+":"+std::to_string(p.targetInfo.refreshRate.Numerator)+"/"+
            std::to_string(p.targetInfo.refreshRate.Denominator));
        }
        std::sort(physical.begin(),physical.end());
        std::string physicalKey;for(const auto& entry:physical)physicalKey+=entry+";";
        auto now=GetTickCount64();
        if(physicalKey!=lastPhysical){lastPhysical=physicalKey;stableSince=now;}
        bool ready=!physical.empty() && now-stableSince>=720;
        bool geometry[2]={size_matches(bounds[0],modesWanted[0])||(!physicalKey.empty()&&resolutionFallback[0]==physicalKey),
                          size_matches(bounds[1],modesWanted[1])||(!physicalKey.empty()&&resolutionFallback[1]==physicalKey)};
        bool overlap=IntersectRect(&common,&bounds[0],&bounds[1]);
        bool independent=found[0]&&found[1]&&!shared[0]&&!shared[1]&&!overlapsPhysical[0]&&!overlapsPhysical[1]&&names[0]!=names[1]&&!overlap;
        bool ok=independent&&geometry[0]&&geometry[1];
"""+s[stop:]
    start=s.index("        if(!ok){monitors[0].clear();monitors[1].clear();std::remove(\"config/screens.txt\");}")
    stop=s.index("\n      }\n      return false;",start)
    s=s[:start]+"""        // Keep the last published bindings during transient Windows re-enumeration.
        // Capture still resolves a concrete SDS output and cannot fall back to the desktop.
        if(!ok&&ready){
          const int i=!found[0]||shared[0]||overlapsPhysical[0]?0:
                      !found[1]||shared[1]||overlapsPhysical[1]||overlap?1:
                      !geometry[0]?0:!geometry[1]?1:-1;
          if(i>=0&&(!lastAttempt[i]||now-lastAttempt[i]>=1000)){
            lastAttempt[i]=now;
            if(!extendOwned(ids[i],i?"SDS P2":"SDS P1")){
              if(independent){
                resolutionFallback[i]=physicalKey;
                log("P"+std::to_string(i+1)+" requested mode rejected by driver; retaining "+describe(bounds[i])+" and scaling the stream");
              } else if(!(modesWanted[i]==DisplaySize{})) {
                log("P"+std::to_string(i+1)+" requested mode rejected; trying default 1920x1080");
                modesWanted[i]={};
              }
            }
          }
        }"""+s[stop:]
    s=replace(s,"#include <vector>","#include <vector>\n#include <algorithm>")
    s=replace(s,"if(!(created[i]=AddVirtualDisplay(dev,display_width,display_height,60000,guids[i],name,i?\"SDS002\":\"SDS001\",out))){","""auto mode=modesWanted[i];
      created[i]=AddVirtualDisplay(dev,mode.width,mode.height,60000,guids[i],name,i?"SDS002":"SDS001",out);
      if(!created[i]&&!(mode==DisplaySize{})){
        log("P"+std::to_string(i+1)+" AddVirtualDisplay rejected; retrying 1920x1080");
        modesWanted[i]={};
        created[i]=AddVirtualDisplay(dev,display_width,display_height,60000,guids[i],name,i?"SDS002":"SDS001",out);
      }
      if(!created[i]){""")
    s=replace(s, "    log(\"Fresh session epoch=", "    {std::lock_guard routeLock(topology);for(int i=0;i<2;i++){modesWanted[i]={};resolutionFallback[i].clear();}}\n    log(\"Fresh session epoch=")
    s=replace(s,"const std::string& identity){", "const std::string& identity,int width,int height){")
    s=replace(s, "    log(\"Seat reserved epoch=", """    if(!seats.online(lease.seat)){
      std::lock_guard routeLock(topology);
      auto i=lease.seat-1;
      auto requested=width>0&&height>0?client_size(width,height):modesWanted[i];
      if(!(modesWanted[i]==requested)){modesWanted[i]=requested;resolutionFallback[i].clear();}
      log("P"+std::to_string(lease.seat)+" requested "+std::to_string(width)+"x"+std::to_string(height)+
          " display target "+std::to_string(requested.width)+"x"+std::to_string(requested.height));
    }
    log("Seat reserved epoch=""")
    s=replace(s, "SeatLease claim(std::uint32_t request){", "SeatLease claim(std::uint32_t request,int width,int height){")
    s=replace(s, "    log(\"P\"+std::to_string(lease.seat)+\" connected epoch=", """    if(width>0&&height>0){
      bool changed=false;
      {
        std::lock_guard routeLock(topology);
        auto i=lease.seat-1;auto requested=client_size(width,height);
        changed=!(modesWanted[i]==requested);
        if(changed){modesWanted[i]=requested;resolutionFallback[i].clear();}
      }
      if(changed&&!resolvePair(ownedIds)){
        log("P"+std::to_string(lease.seat)+" RTSP resize pending; using existing SDS display binding");
      }
    }
    log("P"+std::to_string(lease.seat)+" encoded "+std::to_string(width)+"x"+std::to_string(height));
    log("P"+std::to_string(lease.seat)+" connected epoch=""")
    return s

def http(s):
    start=s.index("    bool revert_display_configuration {false};")
    s=s[:start]+s[start:].replace("    bool revert_display_configuration {false};\n","",1)
    s=replace(s,"    revert_display_configuration = false;\n","")
    s=replace(s,"\n      if (revert_display_configuration) {\n        display_device::revert_configuration();\n      }\n","\n")
    start=s.index("    if (!sds::prepare()) {")
    stop=s.index("    auto launch_session",start)
    s=s[:start]+s[stop:]
    s=replace(s,"sds::reserve(launch_session->id,identity)","sds::reserve(launch_session->id,identity,launch_session->width,launch_session->height)",2)
    s=replace(s,"    if(sds_new_session)input::prime_sds_gamepads();","""    if (!sds::prepare()) {
      tree.put("root.gamesession",0); tree.put("root.<xmlattr>.status_code",503);
      tree.put("root.<xmlattr>.status_message","SDS could not create two displays");return;
    }
    if(sds_new_session)input::prime_sds_gamepads();""")
    start=s.index("      // The display should be restored")
    stop=s.index("      // Probe encoders again",start)
    s=s[:start]+s[stop:]
    start=s.index("      // We want to prepare display only if there are no active sessions")
    stop=s.index("      // Probe encoders again",start)
    s=s[:start]+s[stop:]
    s=replace(s,'    BOOST_LOG(info)<<"SDS Resume retained current seat generation";','''    if (!sds::prepare()) {
      tree.put("root.resume",0);tree.put("root.<xmlattr>.status_code",503);
      tree.put("root.<xmlattr>.status_message","SDS displays unavailable");return;
    }
    BOOST_LOG(info)<<"SDS Resume retained current seat generation";''')
    return replace(s,'''    // The config needs to be reverted regardless of whether "proc::proc.terminate()" was called or not.
    display_device::revert_configuration();''',"    sds::cleanup();")

def tray(s):
    s=replace(s,'   AppendMenuW(m,MF_STRING,6,L"Exit Dual Screen");','   AppendMenuW(m,MF_STRING,8,L"Restart Dual Screen");\n   AppendMenuW(m,MF_STRING,6,L"Exit Dual Screen");')
    return replace(s,"    case 6:\n     if(!exiting){","""    case 8:
     if(!exiting){
      if(MessageBoxW(window,L"Restart Sunshine Dual Screen? Active streams will disconnect.",L"Restart Dual Screen",
                     MB_OKCANCEL|MB_ICONQUESTION)!=IDOK)break;
      const std::wstring args=L"-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \\"Restart-SDS.ps1\\" -PreviousHostId "+
        std::to_wstring(GetCurrentProcessId());
      if((INT_PTR)ShellExecuteW(window,L"open",L".\\\\SDS-Hidden.exe",args.c_str(),nullptr,SW_HIDE)<=32){
        mark("Tray restart could not start its launcher");break;
      }
      mark("Tray restart requested");
     }
     [[fallthrough]];
    case 6:
     if(!exiting){""")

edit("sds_geometry.h",geometry)
edit("sds_seats.h",ledger)
edit("sds.h",header)
edit("sds.cpp",screens)
edit("nvhttp.cpp",http)
edit("stream.cpp",lambda s:replace(s,"sds::claim(session.launch_session_id)","sds::claim(session.launch_session_id,session.config.monitor.width,session.config.monitor.height)"))
edit("sds_tray.cpp",tray)
edit("sds_routes.h",lambda s:replace(s,'{L"GB",L"Gearboy.exe"}','{L"GBA",L"visualboyadvance-m.exe"},{L"GB",L"Gearboy.exe"}'))
