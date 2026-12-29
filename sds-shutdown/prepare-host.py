"""Apply the shutdown changes after the display/GBA host sources are staged."""
from pathlib import Path

def replace(s, before, after, count=1):
    if s.count(before) != count:
        raise ValueError(f"Expected {count} occurrence(s) of {before[:110]!r}; found {s.count(before)}")
    return s.replace(before, after)

def edit(name, transform):
    p = Path("multi/src") / name
    p.write_text(transform(p.read_text()), encoding="utf-8")

def display(s):
    s=replace(s,'#include <fstream>','#include <fstream>\n#include <memory>')
    s=replace(s,'    std::mutex topology;','''    std::mutex topology;
    std::mutex game_shutdown;
    std::atomic_bool finishing{false};''')
    s=replace(s,'      for(;!stop.stop_requested();Sleep(350)){','''      for(;!stop.stop_requested();Sleep(350)){
        if(finishing.load())continue;''')
    s=replace(s,'if(wasGame&&!game){input::frontend_handoff();','if(wasGame&&!game){prev[0]=nullptr;input::frontend_handoff();')
    s=replace(s,'          if(!h||(!k&&game)){prev[k]=nullptr;continue;}','''          if(!h){prev[k]=nullptr;continue;}
          const bool background_frontend=k==0&&game;''')
    s=replace(s,'          if(IsZoomed(h)||IsIconic(h)){ShowWindowAsync(h,SW_RESTORE);continue;}','''          if(IsIconic(h)&&background_frontend)continue;
          if(!background_frontend&&(IsZoomed(h)||IsIconic(h))){ShowWindowAsync(h,SW_RESTORE);continue;}''')
    s=replace(s,'LONG desired=(style&~WS_OVERLAPPEDWINDOW)|WS_POPUP;', 'LONG desired=(style&~(WS_OVERLAPPEDWINDOW|(background_frontend?WS_MAXIMIZE:0)))|WS_POPUP;')
    s=replace(s,'''          if(!SetWindowPos(h,HWND_TOP,x,y,width,height,SWP_ASYNCWINDOWPOS|SWP_FRAMECHANGED|SWP_SHOWWINDOW|(k?SWP_NOACTIVATE:0))){
            log(label+" move error "+std::to_string(GetLastError()));
          }
          if(!k&&tries[k]<=2''','''          const auto place=background_frontend?HWND_BOTTOM:HWND_TOP;
          UINT flags=SWP_ASYNCWINDOWPOS|SWP_FRAMECHANGED;
          if(!background_frontend)flags|=SWP_SHOWWINDOW;
          if(k||background_frontend)flags|=SWP_NOACTIVATE;
          if(!SetWindowPos(h,place,x,y,width,height,flags)){
            log(label+" move error "+std::to_string(GetLastError()));
          }else if(background_frontend&&!EqualRect(&cur,&r)){
            log("Frontend splash repositioned behind the game on P1");
          }
          if(!background_frontend&&!k&&tries[k]<=2''')
    s=replace(s,'  void cleanup(){std::lock_guard lock(guard);closePair();}',r'''  void close_games(const char* reason){
    std::lock_guard lock(game_shutdown);
    finishing.store(true);
    log(std::string("Shutdown BEGIN ")+reason);
    struct OwnedGame {
      DWORD pid;
      std::unique_ptr<void,decltype(&CloseHandle)> process;
    };
    std::vector<OwnedGame> games;
    for(int seat=1;seat<=2;seat++){
      DWORD candidates[]={0,audioTarget(seat)};
      std::ifstream("config/p"+std::to_string(seat)+".pid")>>candidates[0];
      for(auto pid:candidates){
        if(!pid||std::any_of(games.begin(),games.end(),[&](const auto& g){return g.pid==pid;}))continue;
        std::unique_ptr<void,decltype(&CloseHandle)> p(OpenProcess(SYNCHRONIZE|PROCESS_TERMINATE|PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid),CloseHandle);
        if(!p||WaitForSingleObject(p.get(),0)!=WAIT_TIMEOUT)continue;
        wchar_t path[2048]{};DWORD count=2048;
        if(!QueryFullProcessImageNameW(p.get(),0,path,&count)||absoluteRole(path)!=seat){
          log("Shutdown skipped unverified P"+std::to_string(seat)+" PID "+std::to_string(pid));
          continue;
        }
        games.push_back({pid,std::move(p)});
      }
    }
    for(auto& game:games){
      log("Shutdown requesting WM_CLOSE PID "+std::to_string(game.pid));
      EnumWindows([](HWND h,LPARAM value)->BOOL{
        auto& g=*reinterpret_cast<OwnedGame*>(value);
        DWORD owner=0;GetWindowThreadProcessId(h,&owner);
        if(owner==g.pid&&IsWindowVisible(h)&&WaitForSingleObject(g.process.get(),0)==WAIT_TIMEOUT)
          PostMessageW(h,WM_CLOSE,0,0);
        return TRUE;
      },reinterpret_cast<LPARAM>(&game));
    }
    const auto until=GetTickCount64()+2200;
    for(auto& game:games){
      auto now=GetTickCount64();
      auto result=WaitForSingleObject(game.process.get(),static_cast<DWORD>(now<until?until-now:0));
      if(result==WAIT_OBJECT_0)log("Shutdown emulator exited PID "+std::to_string(game.pid));
      else if(result==WAIT_TIMEOUT){
        auto stopped=TerminateProcess(game.process.get(),1)!=FALSE;
        log("Shutdown deadline reached PID "+std::to_string(game.pid)+(stopped?"; terminated":"; terminate failed"));
      }else log("Shutdown process wait failed PID "+std::to_string(game.pid));
    }
    log("Shutdown emulator stage complete");
  }
  void cleanup(){std::lock_guard lock(guard);closePair();}''')
    return replace(s,'    std::lock_guard lock(guard);seats.fresh();placement_revision=seats.epoch();',
                     '    std::lock_guard lock(guard);seats.fresh();placement_revision=seats.epoch();finishing.store(false);')

def http(s):
    return replace(s,'''    sds::end("client cancel/reset");
    rtsp_stream::terminate_sessions();''','''    sds::close_games("Moonlight Quit App");
    sds::end("client cancel/reset");
    BOOST_LOG(info) << "SDS shutdown stopping streams (Quit App)";
    rtsp_stream::terminate_sessions();
    BOOST_LOG(info) << "SDS shutdown streams stopped (Quit App)";''')

def tray(s):
    start=s.index("      wchar_t name[128]{};",s.index("    case 6:"))
    stop=s.index('      mark("Tray exit requested");',start)
    return replace(s[:start]+s[stop:],'Sunshine Dual Screen   0.1.2f','Sunshine Dual Screen (Shutdown Test)')

def main(s):
    s=replace(s,'''  std::jthread trayThread;
  if(config::sunshine.system_tray)
    trayThread = sds::tray(config::sunshine.port+1,[shutdown_event](){shutdown_event->raise(true);});''','''  std::jthread trayStopWorker;
  std::jthread trayThread;
  if(config::sunshine.system_tray)
    trayThread = sds::tray(config::sunshine.port+1,[&trayStopWorker,shutdown_event](){
      trayStopWorker=std::jthread([shutdown_event]{
        sds::close_games("tray Exit or Restart");
        sds::end("tray Exit or Restart");
        wchar_t name[128]{};
        DWORD count=GetEnvironmentVariableW(L"SDS_EXIT_EVENT",name,128);
        if(count&&count<128){
          HANDLE signal=OpenEventW(EVENT_MODIFY_STATE,FALSE,name);
          if(signal){SetEvent(signal);CloseHandle(signal);}
        }
        shutdown_event->raise(true);
      });
    });''')
    s=replace(s,'  if (trayThread.joinable()) trayThread.join();','  if (trayThread.joinable()) trayThread.join();\n  if (trayStopWorker.joinable()) trayStopWorker.join();')
    return replace(s,'  httpThread.join();\n  sds::mark("Releasing SDS virtual monitors");','''  httpThread.join();
  sds::mark("Closing remaining SDS application group");
  proc::proc.terminate();
  sds::mark("Releasing SDS virtual monitors");''')

def video(s):
    s=replace(s,'            while (display_wp->use_count() != 1) {','            while (capture_ctx_queue->running() && display_wp->use_count() > 1) {')
    s=replace(s,'            while (capture_ctx_queue->running()) {\n              // Release the display','''            if(!capture_ctx_queue->running()||capture_ctxs.empty())return;

            while (capture_ctx_queue->running()) {
              // Release the display''')
    s=replace(s,'''    auto images = std::make_shared<img_event_t::element_type>();
    auto lg = util::fail_guard([&]() {
      images->stop();
      shutdown_event->raise(true);
    });''','''    auto images = std::make_shared<img_event_t::element_type>();''')
    return replace(s,'''    auto ref = group_ref ? std::move(group_ref) : capture_thread_async.ref();
    if (!ref) {''','''    auto ref = group_ref ? std::move(group_ref) : capture_thread_async.ref();
    // Release queued frames before the context's last reference joins capture.
    auto stop_images = util::fail_guard([&]() {
      images->stop();
      while(images->try_pop()){}
      shutdown_event->raise(true);
    });
    if (!ref) {''')

def stream(s):
    s=replace(s,'''      auto task = []() {
        BOOST_LOG(fatal) << "Hang detected! Session failed to terminate in 10 seconds."sv;''','''      auto phase=std::make_shared<std::atomic<int>>(0);
      const auto seat=session.session_id;
      auto task = [phase,seat]() {
        const char* wait[]={"video","audio","control","input or final callbacks"};
        BOOST_LOG(fatal) << "Hang detected! Session failed to terminate in 10 seconds. SDS seat "
                         << seat << " waiting on " << wait[phase->load()];''')
    s=replace(s,'''      BOOST_LOG(debug) << "Waiting for video to end..."sv;
      session.videoThread.join();
      BOOST_LOG(debug) << "Waiting for audio to end..."sv;
      session.audioThread.join();
      BOOST_LOG(debug) << "Waiting for control to end..."sv;
      session.controlEnd.view();''','''      BOOST_LOG(info) << "SDS shutdown P" << seat << " waiting for video";
      if(session.videoThread.joinable())session.videoThread.join();
      phase->store(1);
      BOOST_LOG(info) << "SDS shutdown P" << seat << " video stopped; waiting for audio";
      if(session.audioThread.joinable())session.audioThread.join();
      phase->store(2);
      BOOST_LOG(info) << "SDS shutdown P" << seat << " audio stopped; waiting for control";
      session.controlEnd.view();
      phase->store(3);
      BOOST_LOG(info) << "SDS shutdown P" << seat << " control stopped";''')
    s=replace(s,'      BOOST_LOG(debug) << "Session ended"sv;','      BOOST_LOG(info) << "SDS shutdown P" << seat << " stream ended";')
    start=s.index('    auto current_time = start_time;',s.index('  int recv_ping('))
    end=s.index('      TUPLE_2D_REF(recv_peer, msg, *msg_opt);',start)
    s=s[:start]+'''    const auto deadline=start_time+timeout;
    while(!session->shutdown_event->peek()){
      const auto remaining=std::chrono::duration_cast<std::chrono::milliseconds>(deadline-std::chrono::steady_clock::now());
      if(remaining<=0ms)break;
      auto msg_opt=messages->pop(std::min(remaining,100ms));
      if(!msg_opt)continue;

'''+s[end:]
    return replace(s,'        current_time = std::chrono::steady_clock::now();\n        continue;','        continue;')

def rtsp(s):
    s=replace(s,'#include <format>','#include <format>\n#include <mutex>')
    s=replace(s,'      return (int) _session_slots->size();','      return (int) (_session_slots->size()+draining);')
    start=s.index('    void clear(bool all = true) {')
    stop=s.index('    /**\n     * @brief Removes',start)
    s=s[:start]+'''    void clear(bool all = true) {
      reap(all,[all](const auto& slot){return all||stream::session::state(slot)==stream::session::state_e::STOPPING;});
    }

    void clear_by_cert(std::string_view cert) {
      reap(true,[cert](const auto& slot){return stream::session::client_cert(slot)==cert;});
    }

    template<class Match> void reap(bool wait,Match match) {
      std::unique_lock admission{reaping,std::defer_lock};
      if(wait)admission.lock();
      else if(!admission.try_lock())return;
      std::vector<std::shared_ptr<stream::session_t>> retiring;
      {
        auto lg=_session_slots.lock();
        for(auto i=_session_slots->begin();i!=_session_slots->end();){
          if(match(**i)){
            retiring.emplace_back(*i);
            i=_session_slots->erase(i);
          }else ++i;
        }
        draining=retiring.size();
      }
      // Each session stays alive via its owned shared pointer. Signal both
      // before waiting for either, without holding the session-list lock.
      auto done=util::fail_guard([&]{
        auto lg=_session_slots.lock();draining=0;
      });
      for(auto& slot:retiring)stream::session::stop(*slot);
      for(auto& slot:retiring)stream::session::join(*slot);
    }

'''+s[stop:]
    return replace(s,'    sync_util::sync_t<std::set<std::shared_ptr<stream::session_t>>> _session_slots;', '''    sync_util::sync_t<std::set<std::shared_ptr<stream::session_t>>> _session_slots;
    std::mutex reaping;
    std::size_t draining=0;  // protected by _session_slots''')

edit("sds.cpp",display)
edit("sds.h",lambda s:replace(s,'  void cleanup();','  void cleanup();\n  void close_games(const char* reason);'))
edit("sds_tray.cpp",tray)
edit("main.cpp",main)
edit("nvhttp.cpp",http)
edit("video.cpp",video)
edit("rtsp.cpp",rtsp)
edit("stream.cpp",stream)
