#include "common.h"
#include <tlhelp32.h>
#include <cstdio>
#include <thread>
#include <atomic>
#include <unordered_map>
static BOOL CALLBACK closewin(HWND w,LPARAM pid){DWORD p=0;GetWindowThreadProcessId(w,&p);if(p==(DWORD)pid)PostMessageW(w,WM_CLOSE,0,0);return TRUE;}
static std::atomic<int> quit{0};
int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR,int){
 int count=0;auto a=CommandLineToArgvW(GetCommandLineW(),&count);if(count<5)return 2;
 std::wstring exe=a[1],cwd=a[2],pidfile=a[3],args=a[4];LocalFree(a);
 auto dir=parentdir(ownfile());SetEnvironmentVariableW(L"SDS_NATIVE_TOOLS",dir.c_str());
 HANDLE job=CreateJobObjectW(0,0);JOBOBJECT_EXTENDED_LIMIT_INFORMATION lim{};lim.BasicLimitInformation.LimitFlags=JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
 if(!job||!SetInformationJobObject(job,JobObjectExtendedLimitInformation,&lim,sizeof(lim)))return 3;
 std::wstring cmd=quote(exe)+L" "+args;STARTUPINFOW si{sizeof(si)};PROCESS_INFORMATION pi{};
 if(!CreateProcessW(exe.c_str(),cmd.data(),0,0,FALSE,CREATE_SUSPENDED|CREATE_NO_WINDOW,0,cwd.c_str(),&si,&pi)){logline(L"UI CreateProcess failed="+std::to_wstring(GetLastError()));CloseHandle(job);return 4;}
 BOOL wow=FALSE;IsWow64Process(pi.hProcess,&wow);
 auto helper=dir+(wow?L"\\SDS-Injector32.exe":L"\\SDS-Injector64.exe");auto dll=dir+(wow?L"\\NativeSeat32.dll":L"\\NativeSeat64.dll");auto icmd=quote(helper)+L" "+std::to_wstring(pi.dwProcessId)+L" "+quote(dll);
 STARTUPINFOW isi{sizeof(isi)};PROCESS_INFORMATION ipi{};bool injected=false;
 if(AssignProcessToJobObject(job,pi.hProcess)&&CreateProcessW(helper.c_str(),icmd.data(),0,0,FALSE,CREATE_NO_WINDOW,0,dir.c_str(),&isi,&ipi)){if(WaitForSingleObject(ipi.hProcess,25000)==WAIT_OBJECT_0){DWORD code=9;GetExitCodeProcess(ipi.hProcess,&code);injected=code==0;}else TerminateProcess(ipi.hProcess,9);CloseHandle(ipi.hThread);CloseHandle(ipi.hProcess);}
 if(!injected){logline(L"UI injection failed; owned process terminated");TerminateProcess(pi.hProcess,5);CloseHandle(pi.hThread);CloseHandle(pi.hProcess);CloseHandle(job);return 5;}
 {HANDLE f=CreateFileW(pidfile.c_str(),GENERIC_WRITE,FILE_SHARE_READ,0,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,0);if(f!=INVALID_HANDLE_VALUE){auto s=std::to_string(pi.dwProcessId);DWORD n;WriteFile(f,s.data(),(DWORD)s.size(),&n,0);CloseHandle(f);}}
 logline(L"job root ready PID="+std::to_wstring(pi.dwProcessId));ResumeThread(pi.hThread);CloseHandle(pi.hThread);
 
 std::thread input([]{
  char b[64];DWORD n=0;auto h=GetStdHandle(STD_INPUT_HANDLE);std::string pending;
  while(ReadFile(h,b,sizeof(b),&n,0)&&n){
   pending.append(b,n);if(pending.rfind("\xEF\xBB\xBF",0)==0)pending.erase(0,3);
   size_t end;while((end=pending.find('\n'))!=pending.npos){auto line=pending.substr(0,end);pending.erase(0,end+1);if(!line.empty()&&line.back()=='\r')line.pop_back();if(line=="quit"){logline(L"launcher stdin command=quit");quit=1;return;}if(!line.empty())logline(L"launcher stdin ignored non-quit line bytes="+std::to_wstring(line.size()));}
   if(pending.size()>1024)pending.clear();
  }
  logline(L"launcher stdin closed/error="+std::to_wstring(GetLastError()));quit=2;
 });input.detach();
 // A UI root may hand off to a child game and exit normally. Keep the owned
 // job alive until all its processes exit, or the launcher requests cleanup.
 auto members=[&](){std::vector<DWORD> ids;struct {JOBOBJECT_BASIC_PROCESS_ID_LIST list;ULONG_PTR extra[511];} data{};
  if(QueryInformationJobObject(job,JobObjectBasicProcessIdList,&data,sizeof(data),0))for(DWORD i=0;i<data.list.NumberOfProcessIdsInList&&i<512;i++)ids.push_back((DWORD)data.list.ProcessIdList[i]);return ids;};
 std::unordered_map<DWORD,HANDLE> observed;bool rootReported=false;DWORD rootCode=STILL_ACTIVE;ULONGLONG publish=0;std::wstring reason;
 auto poll=[&](){
  auto ids=members();
  for(auto id:ids)if(!observed.count(id)){auto h=OpenProcess(SYNCHRONIZE|PROCESS_QUERY_LIMITED_INFORMATION,FALSE,id);BOOL inside=FALSE;if(h&&IsProcessInJob(h,job,&inside)&&inside)observed[id]=h;else if(h)CloseHandle(h);}
  for(auto it=observed.begin();it!=observed.end();){if(WaitForSingleObject(it->second,0)==WAIT_OBJECT_0){DWORD code=0;GetExitCodeProcess(it->second,&code);logline(L"owned process exited PID="+std::to_wstring(it->first)+L" code="+std::to_wstring(code));CloseHandle(it->second);it=observed.erase(it);}else ++it;}
  if(GetTickCount64()>=publish){
   publish=GetTickCount64()+500;auto next=pidfile+L".members.next",dest=pidfile+L".members";
   HANDLE f=CreateFileW(next.c_str(),GENERIC_WRITE,FILE_SHARE_READ,0,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,0);
   if(f!=INVALID_HANDLE_VALUE){std::string text=std::to_string(pi.dwProcessId)+"\n";for(auto id:ids)text+=std::to_string(id)+"\n";DWORD wrote;WriteFile(f,text.data(),(DWORD)text.size(),&wrote,0);CloseHandle(f);MoveFileExW(next.c_str(),dest.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH);}
  }
  return ids;
 };
 for(;;){
  auto ids=poll();
  if(!rootReported&&WaitForSingleObject(pi.hProcess,0)==WAIT_OBJECT_0){GetExitCodeProcess(pi.hProcess,&rootCode);rootReported=true;logline(L"UI root exited PID="+std::to_wstring(pi.dwProcessId)+L" code="+std::to_wstring(rootCode)+L" owned-members="+std::to_wstring(ids.size())+L"; child job retained while alive");}
  if(quit){reason=quit==1?L"launcher quit command":L"launcher stdin closed/error";break;}
  if(ids.empty()){reason=L"owned job empty";break;}
  Sleep(100);
 }
 logline(L"runner exit reason="+reason+L" root-code="+std::to_wstring(rootCode)+L" remaining-owned="+std::to_wstring(members().size()));
 // Let a TP game exit before closing its UI, so UI exit monitoring can finish.
 auto current=members();for(auto id:current)if(id!=pi.dwProcessId)EnumWindows(closewin,(LPARAM)id);
 if(current.size()>1){logline(L"shutdown: child close requested before UI root");for(int i=0;i<20&&members().size()>1;i++)Sleep(100);}
 EnumWindows(closewin,(LPARAM)pi.dwProcessId);
 for(int i=0;i<30;i++){JOBOBJECT_BASIC_ACCOUNTING_INFORMATION info{};QueryInformationJobObject(job,JobObjectBasicAccountingInformation,&info,sizeof(info),0);if(!info.ActiveProcesses)break;Sleep(100);}
 logline(L"closing owned job only; remaining="+std::to_wstring(members().size()));TerminateJobObject(job,0);for(auto &entry:observed)CloseHandle(entry.second);DeleteFileW((pidfile+L".members").c_str());DeleteFileW((pidfile+L".members.next").c_str());CloseHandle(pi.hProcess);CloseHandle(job);return reason==L"owned job empty"&&rootCode!=STILL_ACTIVE?(int)rootCode:0;
}
