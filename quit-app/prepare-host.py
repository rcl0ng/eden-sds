"""Close the RetroBat Link frontend before draining video on an explicit exit."""
from pathlib import Path


def replace(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError(f"Unexpected source: {old[:105]!r}")
    return text.replace(old, new)


def edit(name, old, new):
    path = Path("multi/src") / name
    path.write_text(replace(path.read_text(encoding="utf-8"), old, new), encoding="utf-8")


edit("sds.cpp", "#include <fstream>", "#include <fstream>\n#include <tlhelp32.h>")
edit("sds.cpp", '''  void cleanup(){std::lock_guard lock(guard);closePair();}''', r'''  void close_frontend(){
    log("Shutdown frontend stage begin");
    wchar_t module[2048]{};
    const auto length=GetModuleFileNameW(nullptr,module,2048);
    if(!length||length>=2048){log("Shutdown frontend: no host image path");return;}
    std::wstring base(module,length);
    const auto slash=base.find_last_of(L'\\');
    const auto parent=slash==std::wstring::npos||!slash?std::wstring::npos:base.find_last_of(L'\\',slash-1);
    if(parent==std::wstring::npos||parent<3){log("Shutdown frontend: invalid host directory");return;}
    base.resize(parent+1);

    using Handle=std::unique_ptr<void,decltype(&CloseHandle)>;
    const auto raw=CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0);
    if(raw==INVALID_HANDLE_VALUE){log("Shutdown frontend: process snapshot failed");return;}
    Handle snapshot(raw,CloseHandle);
    struct Frontend {
      DWORD pid;
      Handle process;
    };
    std::vector<Frontend> owned;
    PROCESSENTRY32W entry{};
    entry.dwSize=sizeof(entry);
    for(auto more=Process32FirstW(snapshot.get(),&entry);more;more=Process32NextW(snapshot.get(),&entry)){
      if(_wcsicmp(entry.szExeFile,L"emulationstation.exe"))continue;
      Handle process(OpenProcess(SYNCHRONIZE|PROCESS_TERMINATE|PROCESS_QUERY_LIMITED_INFORMATION,
                                 FALSE,entry.th32ProcessID),CloseHandle);
      if(!process||WaitForSingleObject(process.get(),0)!=WAIT_TIMEOUT)continue;
      wchar_t path[2048]{};
      DWORD count=2048;
      if(!QueryFullProcessImageNameW(process.get(),0,path,&count)||roleFor(std::wstring(path,count),base)!=0)continue;
      owned.push_back({entry.th32ProcessID,std::move(process)});
    }
    for(auto &frontend:owned){
      log("Shutdown frontend requesting WM_CLOSE PID "+std::to_string(frontend.pid));
      EnumWindows([](HWND window,LPARAM value)->BOOL{
        const auto &target=*reinterpret_cast<const Frontend*>(value);
        DWORD pid=0;
        GetWindowThreadProcessId(window,&pid);
        if(pid==target.pid&&!GetWindow(window,GW_OWNER)&&WaitForSingleObject(target.process.get(),0)==WAIT_TIMEOUT)
          PostMessageW(window,WM_CLOSE,0,0);
        return TRUE;
      },reinterpret_cast<LPARAM>(&frontend));
    }
    const auto deadline=GetTickCount64()+1500;
    for(auto &frontend:owned){
      const auto now=GetTickCount64();
      const auto result=WaitForSingleObject(frontend.process.get(),static_cast<DWORD>(now<deadline?deadline-now:0));
      std::string message="Shutdown frontend PID "+std::to_string(frontend.pid);
      if(result==WAIT_OBJECT_0)message+=" closed";
      else if(result==WAIT_TIMEOUT){
        if(TerminateProcess(frontend.process.get(),1)){
          message+=WaitForSingleObject(frontend.process.get(),200)==WAIT_OBJECT_0
            ?" terminated after grace period":" termination requested";
        }else message+=" forced close failed: "+std::to_string(GetLastError());
      }else message+=" wait failed: "+std::to_string(GetLastError());
      log(message);
    }
    log(owned.empty()?"Shutdown frontend stage complete; no RetroBat Link frontend found":
                      "Shutdown frontend stage complete");
  }
  void cleanup(){std::lock_guard lock(guard);closePair();}''')
edit("sds.h", "  void close_games(const char* reason);",
     "  void close_games(const char* reason);\n  void close_frontend();")
edit("nvhttp.cpp", '''    sds::close_games("Moonlight Quit App");
    sds::end("client cancel/reset");''', '''    sds::close_games("Moonlight Quit App");
    sds::close_frontend();
    sds::end("client cancel/reset");''')
edit("main.cpp", '''        sds::close_games("tray Exit or Restart");
        sds::end("tray Exit or Restart");''', '''        sds::close_games("tray Exit or Restart");
        sds::close_frontend();
        sds::end("tray Exit or Restart");''')

video_path = Path("multi/src/video.cpp")
video = video_path.read_text(encoding="utf-8")
start = video.index("  void encode_run(\n")
end = video.index("  input::touch_port_t make_port(", start)
worker = video[start:end]
worker = replace(worker, "    void *channel_data\n", "    void *channel_data,\n    int trace_seat = 0\n")
worker = replace(worker, "    auto session = make_encode_session(", '''    const auto trace_shutdown = mail->event<bool>(mail::shutdown);
    auto session_destroyed = util::fail_guard([&] {
      if (trace_seat && trace_shutdown->peek())
        BOOST_LOG(info) << "SDS video P" << trace_seat << " encoder scope released";
    });
    auto session = make_encode_session(''')
worker = replace(worker, "    auto fail_guard = util::fail_guard([&encoder, &session] {", '''    auto fail_guard = util::fail_guard([&encoder, &session, &trace_shutdown, trace_seat] {
      if (trace_seat && trace_shutdown->peek())
        BOOST_LOG(info) << "SDS video P" << trace_seat << " leaving encode loop; releasing encoder";''')
video = video[:start] + worker + video[end:]
start = video.index("  void capture_async(\n")
end = video.index("  void capture(\n", start)
worker = video[start:end]
worker = replace(worker, "    auto stop_images = util::fail_guard([&]() {", '''    auto stop_images = util::fail_guard([&]() {
      if (group_name == "SDS" && stop.stop_requested())
        BOOST_LOG(info) << "SDS video P" << session_id << " stopping frame delivery and draining final frame";''')
worker = replace(worker, "      while(images->try_pop()){}", '''      while(images->try_pop()){}
      if (group_name == "SDS" && stop.stop_requested())
        BOOST_LOG(info) << "SDS video P" << session_id << " final frame drained; releasing capture reference";''')
worker = replace(worker, '''        *ref->encoder_p,
        channel_data
      );''', '''        *ref->encoder_p,
        channel_data,
        group_name == "SDS" ? session_id : 0
      );
      if (group_name == "SDS" && stop.stop_requested())
        BOOST_LOG(info) << "SDS video P" << session_id << " encode worker returned";''')
video = video[:start] + worker + video[end:]
video_path.write_text(video, encoding="utf-8")
