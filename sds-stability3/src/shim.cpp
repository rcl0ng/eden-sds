#include "common.h"
#include <iphlpapi.h>
#include <winternl.h>
#include <xinput.h>
#include <MinHook.h>
#include <atomic>
#include <cstring>
#include <algorithm>
#pragma comment(lib,"ws2_32")
static int seat=1;static bool game=false,coreMode=false,inputOnly=false,corePrivate=false;static ULONG selfip=0,peerip=0;static std::atomic<unsigned> tx{0},rx{0},binds{0},pads{0};
static thread_local bool spawning=false;
static std::wstring ns(const wchar_t* name){
 if(!name)return L"";std::wstring s(name),l=lower(s);
 if(l.find(L"teknoparrot")!=l.npos||l.find(L"openparrot")!=l.npos||l.find(L"jvspipe")!=l.npos){auto suffix=L"-SDS-P"+std::to_wstring(seat);if(s.find(suffix)==s.npos){s+=suffix;logline(L"IPC namespace "+s);}}
 return s;
}
#define FN(name) static decltype(&name) real_##name=nullptr
FN(CreateFileW);FN(CreateFileA);FN(CreateNamedPipeW);FN(CreateNamedPipeA);FN(WaitNamedPipeW);FN(WaitNamedPipeA);FN(CreateMutexW);FN(CreateMutexA);FN(CreateFileMappingW);FN(OpenFileMappingW);FN(CreateProcessW);FN(CreateProcessA);
static HANDLE WINAPI hCreateFileW(LPCWSTR n,DWORD a,DWORD s,LPSECURITY_ATTRIBUTES p,DWORD d,DWORD f,HANDLE t){auto v=n?std::wstring(n):L"";if(lower(v).rfind(L"\\\\.\\pipe\\",0)==0)v=ns(n);return real_CreateFileW(n?v.c_str():n,a,s,p,d,f,t);}
static HANDLE WINAPI hCreateFileA(LPCSTR n,DWORD a,DWORD s,LPSECURITY_ATTRIBUTES p,DWORD d,DWORD f,HANDLE t){auto w=wide(n);if(lower(w).rfind(L"\\\\.\\pipe\\",0)==0){auto v=ns(w.c_str());return real_CreateFileW(v.c_str(),a,s,p,d,f,t);}return real_CreateFileA(n,a,s,p,d,f,t);}
static HANDLE WINAPI hCreateNamedPipeW(LPCWSTR n,DWORD a,DWORD m,DWORD c,DWORD o,DWORD i,DWORD t,LPSECURITY_ATTRIBUTES s){auto v=ns(n);return real_CreateNamedPipeW(v.c_str(),a,m,c,o,i,t,s);}
static HANDLE WINAPI hCreateNamedPipeA(LPCSTR n,DWORD a,DWORD m,DWORD c,DWORD o,DWORD i,DWORD t,LPSECURITY_ATTRIBUTES s){auto v=ns(wide(n).c_str());return real_CreateNamedPipeW(v.c_str(),a,m,c,o,i,t,s);}
static BOOL WINAPI hWaitNamedPipeW(LPCWSTR n,DWORD t){auto v=ns(n);return real_WaitNamedPipeW(v.c_str(),t);}
static BOOL WINAPI hWaitNamedPipeA(LPCSTR n,DWORD t){auto v=ns(wide(n).c_str());return real_WaitNamedPipeW(v.c_str(),t);}
static HANDLE WINAPI hCreateMutexW(LPSECURITY_ATTRIBUTES a,BOOL b,LPCWSTR n){auto v=ns(n);return real_CreateMutexW(a,b,n?v.c_str():n);}
static HANDLE WINAPI hCreateMutexA(LPSECURITY_ATTRIBUTES a,BOOL b,LPCSTR n){auto v=ns(wide(n).c_str());return real_CreateMutexW(a,b,n?v.c_str():nullptr);}
static HANDLE WINAPI hCreateFileMappingW(HANDLE f,LPSECURITY_ATTRIBUTES a,DWORD p,DWORD hi,DWORD lo,LPCWSTR n){auto v=ns(n);return real_CreateFileMappingW(f,a,p,hi,lo,n?v.c_str():n);}
static HANDLE WINAPI hOpenFileMappingW(DWORD a,BOOL b,LPCWSTR n){auto v=ns(n);return real_OpenFileMappingW(a,b,n?v.c_str():n);}
static bool injectchild(PROCESS_INFORMATION* pi){
 wchar_t path[32768];DWORD len=32768;if(!QueryFullProcessImageNameW(pi->hProcess,0,path,&len))return false;
 auto base=env(L"SDS_NATIVE_SEAT_ROOT");if(!under(path,base)&&env(L"SDS_NATIVE_TEST")!=L"1")return true;
 BOOL wow=FALSE;IsWow64Process(pi->hProcess,&wow);auto dir=env(L"SDS_NATIVE_TOOLS");std::wstring tool=dir+(wow?L"\\SDS-Injector32.exe":L"\\SDS-Injector64.exe");
 auto dll=dir+(wow?L"\\NativeSeat32.dll":L"\\NativeSeat64.dll");auto cmd=quote(tool)+L" "+std::to_wstring(pi->dwProcessId)+L" "+quote(dll);
 STARTUPINFOW si{sizeof(si)};PROCESS_INFORMATION ip{};
 bool ok=false;if(real_CreateProcessW(tool.c_str(),cmd.data(),0,0,FALSE,CREATE_NO_WINDOW,0,dir.c_str(),&si,&ip)){if(WaitForSingleObject(ip.hProcess,25000)==WAIT_OBJECT_0){DWORD code=9;GetExitCodeProcess(ip.hProcess,&code);ok=code==0;}else TerminateProcess(ip.hProcess,9);CloseHandle(ip.hThread);CloseHandle(ip.hProcess);}
 logline(L"child PID="+std::to_wstring(pi->dwProcessId)+L" shim="+(ok?L"ready ":L"FAILED ")+path);return ok;
}
static BOOL WINAPI hCreateProcessW(LPCWSTR a,LPWSTR c,LPSECURITY_ATTRIBUTES p,LPSECURITY_ATTRIBUTES t,BOOL i,DWORD f,LPVOID e,LPCWSTR d,LPSTARTUPINFOW s,LPPROCESS_INFORMATION r){
 if(spawning)return real_CreateProcessW(a,c,p,t,i,f,e,d,s,r);spawning=true;
 BOOL ok=real_CreateProcessW(a,c,p,t,i,f|CREATE_SUSPENDED|CREATE_NO_WINDOW,e,d,s,r);
 if(ok){if(!injectchild(r)){TerminateProcess(r->hProcess,9);CloseHandle(r->hThread);CloseHandle(r->hProcess);SetLastError(ERROR_DLL_INIT_FAILED);ok=FALSE;}else if(!(f&CREATE_SUSPENDED))ResumeThread(r->hThread);}
 spawning=false;return ok;
}
static BOOL WINAPI hCreateProcessA(LPCSTR a,LPSTR c,LPSECURITY_ATTRIBUTES p,LPSECURITY_ATTRIBUTES t,BOOL i,DWORD f,LPVOID e,LPCSTR d,LPSTARTUPINFOA s,LPPROCESS_INFORMATION r){
 if(spawning)return real_CreateProcessA(a,c,p,t,i,f,e,d,s,r);spawning=true;
 BOOL ok=real_CreateProcessA(a,c,p,t,i,f|CREATE_SUSPENDED|CREATE_NO_WINDOW,e,d,s,r);
 if(ok){if(!injectchild(r)){TerminateProcess(r->hProcess,9);CloseHandle(r->hThread);CloseHandle(r->hProcess);SetLastError(ERROR_DLL_INIT_FAILED);ok=FALSE;}else if(!(f&CREATE_SUSPENDED))ResumeThread(r->hThread);}
 spawning=false;return ok;
}
// Each owned UI and game sees one logical pad (0), mapped to its physical SDS seat.
typedef DWORD(WINAPI* StateFn)(DWORD,XINPUT_STATE*);typedef DWORD(WINAPI* CapsFn)(DWORD,DWORD,XINPUT_CAPABILITIES*);typedef DWORD(WINAPI* VibeFn)(DWORD,XINPUT_VIBRATION*);
typedef DWORD(WINAPI* KeyFn)(DWORD,DWORD,PXINPUT_KEYSTROKE);
static KeyFn keys[4]{};
static StateFn states[4]{},exstates[4]{};static CapsFn caps[4]{};static VibeFn vibes[4]{};
template<int K> DWORD WINAPI statehook(DWORD i,XINPUT_STATE* s){if(i!=0)return ERROR_DEVICE_NOT_CONNECTED;auto r=states[K](seat-1,s);if(!r&&++pads==1)logline(L"first logical pad 0 report; physical slot="+std::to_wstring(seat-1));return r;}
template<int K> DWORD WINAPI keyhook(DWORD i,DWORD flags,PXINPUT_KEYSTROKE key){if(i!=0&&i!=XUSER_INDEX_ANY)return ERROR_DEVICE_NOT_CONNECTED;auto result=keys[K](seat-1,flags,key);if(!result&&key)key->UserIndex=0;return result;}
template<int K> DWORD WINAPI exstatehook(DWORD i,XINPUT_STATE* s){return i==0?exstates[K](seat-1,s):ERROR_DEVICE_NOT_CONNECTED;}
template<int K> DWORD WINAPI caphook(DWORD i,DWORD f,XINPUT_CAPABILITIES* c){return i==0?caps[K](seat-1,f,c):ERROR_DEVICE_NOT_CONNECTED;}
template<int K> DWORD WINAPI vibehook(DWORD i,XINPUT_VIBRATION* v){return i==0?vibes[K](seat-1,v):ERROR_DEVICE_NOT_CONNECTED;}
static void WINAPI enablehook(BOOL){} // Do not disable background pad reports.
static void* keyhooks[]={(void*)keyhook<0>,(void*)keyhook<1>,(void*)keyhook<2>,(void*)keyhook<3>};
static void* exstatehooks[]={(void*)exstatehook<0>,(void*)exstatehook<1>,(void*)exstatehook<2>,(void*)exstatehook<3>};
static void* statehooks[]={(void*)statehook<0>,(void*)statehook<1>,(void*)statehook<2>,(void*)statehook<3>};static void* caphooks[]={(void*)caphook<0>,(void*)caphook<1>,(void*)caphook<2>,(void*)caphook<3>};static void* vibehooks[]={(void*)vibehook<0>,(void*)vibehook<1>,(void*)vibehook<2>,(void*)vibehook<3>};
FN(bind);FN(sendto);FN(recvfrom);FN(connect);FN(WSASendTo);FN(GetAdaptersInfo);FN(GetAdaptersAddresses);FN(gethostbyname);FN(getaddrinfo);FN(GetAddrInfoW);
static bool ipv4(const sockaddr* a,int n){return a&&n>=sizeof(sockaddr_in)&&a->sa_family==AF_INET;}
static sockaddr_in localaddr(const sockaddr* a){auto b=*(sockaddr_in*)a;b.sin_addr.s_addr=selfip;return b;}
static bool broadcast(ULONG ip){ULONG n=ntohl(ip);return n==0xffffffff||(n&0xf0000000)==0xe0000000||(n&255)==255;}
static bool privateip(ULONG ip){ULONG n=ntohl(ip);return (n>>24)==10||(n>>16)==0xc0a8||(n&0xfff00000)==0xac100000;}
static sockaddr_in destination(const sockaddr* a){auto b=*(sockaddr_in*)a;if(broadcast(b.sin_addr.s_addr)||privateip(b.sin_addr.s_addr))b.sin_addr.s_addr=peerip;return b;}
static bool udp(SOCKET s){int t=0,n=sizeof(t);return getsockopt(s,SOL_SOCKET,SO_TYPE,(char*)&t,&n)==0&&t==SOCK_DGRAM;}
static int WSAAPI hbind(SOCKET s,const sockaddr* a,int n){if(game&&!coreMode&&!inputOnly&&ipv4(a,n)){auto b=localaddr(a);auto r=real_bind(s,(sockaddr*)&b,sizeof(b));int error=r?WSAGetLastError():0;++binds;logline(L"bind port="+std::to_wstring(ntohs(b.sin_port))+L" result="+std::to_wstring(r)+L" WSA="+std::to_wstring(error));if(r)WSASetLastError(error);return r;}return real_bind(s,a,n);}
static bool allowedudp(const sockaddr_in& a){return (ntohl(a.sin_addr.s_addr)>>24)==127;}
static int WSAAPI hsendto(SOCKET s,const char* b,int len,int f,const sockaddr* a,int n){if(game&&!coreMode&&!inputOnly&&ipv4(a,n)){auto d=destination(a);if(udp(s)&&!allowedudp(d)){logline(L"blocked non-loopback UDP");WSASetLastError(WSAEACCES);return SOCKET_ERROR;}int r=real_sendto(s,b,len,f,(sockaddr*)&d,sizeof(d));++tx;return r;}return real_sendto(s,b,len,f,a,n);}
static int WSAAPI hrecvfrom(SOCKET s,char* b,int len,int f,sockaddr* a,int* n){int r=real_recvfrom(s,b,len,f,a,n);if(game&&!coreMode&&!inputOnly&&r>=0)++rx;return r;}
static int WSAAPI hconnect(SOCKET s,const sockaddr* a,int n){if(game&&!coreMode&&!inputOnly&&udp(s)&&ipv4(a,n)){auto d=destination(a);if(!allowedudp(d)){WSASetLastError(WSAEACCES);return SOCKET_ERROR;}return real_connect(s,(sockaddr*)&d,sizeof(d));}return real_connect(s,a,n);}
static int WSAAPI hWSASendTo(SOCKET s,LPWSABUF b,DWORD c,LPDWORD sent,DWORD f,const sockaddr* a,int n,LPWSAOVERLAPPED o,LPWSAOVERLAPPED_COMPLETION_ROUTINE cb){if(game&&!coreMode&&!inputOnly&&ipv4(a,n)){auto d=destination(a);if(udp(s)&&!allowedudp(d)){WSASetLastError(WSAEACCES);return SOCKET_ERROR;}++tx;return real_WSASendTo(s,b,c,sent,f,(sockaddr*)&d,sizeof(d),o,cb);}return real_WSASendTo(s,b,c,sent,f,a,n,o,cb);}
static ULONG WINAPI hGetAdaptersInfo(PIP_ADAPTER_INFO a,PULONG n){auto r=real_GetAdaptersInfo(a,n);if(game&&!coreMode&&!inputOnly&&r==ERROR_SUCCESS){for(auto p=a;p;p=p->Next){p->AddressLength=6;const BYTE mac[]={2,0x53,0x44,0x53,0,(BYTE)seat};memcpy(p->Address,mac,6);for(auto ip=&p->IpAddressList;ip;ip=ip->Next){strcpy_s(ip->IpAddress.String,seat==1?"127.0.0.2":"127.0.0.3");strcpy_s(ip->IpMask.String,"255.0.0.0");}strcpy_s(p->GatewayList.IpAddress.String,"127.0.0.1");}}return r;}
static ULONG WINAPI hGetAdaptersAddresses(ULONG f,ULONG flags,PVOID x,PIP_ADAPTER_ADDRESSES a,PULONG n){auto r=real_GetAdaptersAddresses(f,flags,x,a,n);if(game&&!coreMode&&!inputOnly&&r==ERROR_SUCCESS){for(auto p=a;p;p=p->Next){p->PhysicalAddressLength=6;const BYTE mac[]={2,0x53,0x44,0x53,0,(BYTE)seat};memcpy(p->PhysicalAddress,mac,6);for(auto u=p->FirstUnicastAddress;u;u=u->Next)if(ipv4(u->Address.lpSockaddr,u->Address.iSockaddrLength))((sockaddr_in*)u->Address.lpSockaddr)->sin_addr.s_addr=selfip;for(auto g=p->FirstGatewayAddress;g;g=g->Next)if(ipv4(g->Address.lpSockaddr,g->Address.iSockaddrLength))inet_pton(AF_INET,"127.0.0.1",&((sockaddr_in*)g->Address.lpSockaddr)->sin_addr);}}return r;}
static bool localname(const char* n){if(!n)return false;char host[256]{};gethostname(host,sizeof(host));return _stricmp(n,host)==0;}
static hostent* WSAAPI hgethostbyname(const char* n){return real_gethostbyname(game&&!coreMode&&!inputOnly&&localname(n)?(seat==1?"127.0.0.2":"127.0.0.3"):n);}
static int WSAAPI hgetaddrinfo(PCSTR n,PCSTR s,const ADDRINFOA* h,PADDRINFOA* r){return real_getaddrinfo(game&&!coreMode&&!inputOnly&&localname(n)?(seat==1?"127.0.0.2":"127.0.0.3"):n,s,h,r);}
static int WSAAPI hGetAddrInfoW(PCWSTR n,PCWSTR s,const ADDRINFOW* h,PADDRINFOW* r){auto name= n?utf8(n):"";return real_GetAddrInfoW(game&&!coreMode&&!inputOnly&&localname(name.c_str())?(seat==1?L"127.0.0.2":L"127.0.0.3"):n,s,h,r);}
FN(GetForegroundWindow);FN(MessageBoxW);FN(MessageBoxA);
static BOOL CALLBACK ownwindow(HWND w,LPARAM arg){DWORD p=0;GetWindowThreadProcessId(w,&p);if(p==GetCurrentProcessId()&&IsWindowVisible(w)&&!GetWindow(w,GW_OWNER)){*(HWND*)arg=w;return FALSE;}return TRUE;}
static HWND WINAPI hGetForegroundWindow(){HWND w=0;if(game)EnumWindows(ownwindow,(LPARAM)&w);return w?w:real_GetForegroundWindow();}
static int WINAPI hMessageBoxW(HWND w,LPCWSTR t,LPCWSTR c,UINT f){logline(L"dialog title="+(c?std::wstring(c):L"")+L" text="+(t?std::wstring(t):L""));return real_MessageBoxW(w,t,c,f);}
static int WINAPI hMessageBoxA(HWND w,LPCSTR t,LPCSTR c,UINT f){logline(L"dialog title="+wide(c)+L" text="+wide(t));return real_MessageBoxA(w,t,c,f);}

// The UI duplicate-instance check must see its own SDS seat, plus unrelated
// ordinary applications. Never filter a stock UI or any anti-cheat process.
typedef LONG(NTAPI* QueryProcessesFn)(ULONG,PVOID,ULONG,PULONG);
static QueryProcessesFn real_QueryProcesses=nullptr;
static std::atomic<unsigned> uiFiltered{0};
static bool otherSeatUi(SYSTEM_PROCESS_INFORMATION* p){
 if(!p->ImageName.Buffer||!p->ImageName.Length)return false;
 std::wstring name(p->ImageName.Buffer,p->ImageName.Length/sizeof(wchar_t));
 if(_wcsicmp(name.c_str(),L"TeknoParrotUi.exe"))return false;
 DWORD pid=(DWORD)(ULONG_PTR)p->UniqueProcessId;
 if(!pid||pid==GetCurrentProcessId())return false;
 HANDLE h=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid);if(!h)return false;
 wchar_t path[32768];DWORD n=32768;bool ok=QueryFullProcessImageNameW(h,0,path,&n)!=0;CloseHandle(h);
 auto own=env(L"SDS_NATIVE_SEAT_ROOT");if(own.empty()||!ok)return false;
 auto other=parentdir(own)+L"\\SDS-TEKNOPARROT-P"+std::to_wstring(3-seat);
 bool hide=under(std::wstring(path,n),other);
 if(hide&&++uiFiltered<=4)logline(L"UI namespace excludes only other SDS seat UI PID="+std::to_wstring(pid));
 return hide;
}
static LONG NTAPI hQueryProcesses(ULONG kind,PVOID buffer,ULONG size,PULONG returned){
 LONG status=real_QueryProcesses(kind,buffer,size,returned);
 if(status<0||game||!buffer||(kind!=5&&kind!=57))return status;
 ULONG length=returned&&*returned&&*returned<size?*returned:size,offset=0;
 SYSTEM_PROCESS_INFORMATION* previous=nullptr;
 while(offset+sizeof(SYSTEM_PROCESS_INFORMATION)<=length){
  auto current=(SYSTEM_PROCESS_INFORMATION*)((BYTE*)buffer+offset);ULONG next=current->NextEntryOffset;
  if(next&&(next>length-offset||next<sizeof(ULONG)*2))break;
  if(otherSeatUi(current)){
   if(previous)previous->NextEntryOffset=next?(ULONG)((BYTE*)current-(BYTE*)previous)+next:0;
   else current->ImageName.Length=0; // System idle is normally the first record.
  }else previous=current;
  if(!next)break;offset+=next;
 }
 return status;
}
static void hook(HMODULE m,const char* name,void* replacement,void** original){auto p=GetProcAddress(m,name);if(!p)return;auto r=MH_CreateHook((void*)p,replacement,original);if(r!=MH_OK&&r!=MH_ERROR_ALREADY_CREATED)logline(L"hook failure "+((ULONG_PTR)name<=65535?std::to_wstring((ULONG_PTR)name):wide(name))+L" code="+std::to_wstring(r));}
#define HOOK(module,name) hook(module,#name,(void*)h##name,(void**)&real_##name)
static DWORD WINAPI initialize(LPVOID){
 WSADATA wsa{};WSAStartup(MAKEWORD(2,2),&wsa);
 seat=env(L"SDS_NATIVE_SEAT")==L"2"?2:1;coreMode=env(L"SDS_NATIVE_MODE")==L"core"||env(L"SDS_NATIVE_MODE")==L"core-input";corePrivate=env(L"SDS_NATIVE_MODE")==L"core-input";inputOnly=env(L"SDS_NATIVE_MODE")==L"input";auto file=lower(ownfile());game=file.find(L"teknoparrotui.exe")==file.npos;
 inet_pton(AF_INET,seat==1?"127.0.0.2":"127.0.0.3",&selfip);inet_pton(AF_INET,seat==1?"127.0.0.3":"127.0.0.2",&peerip);
 if(MH_Initialize()!=MH_OK)return 1;
 auto k=GetModuleHandleW(L"kernel32.dll");
 if(!game)hook(GetModuleHandleW(L"ntdll.dll"),"NtQuerySystemInformation",(void*)hQueryProcesses,(void**)&real_QueryProcesses);
 HOOK(k,CreateFileW);HOOK(k,CreateFileA);HOOK(k,CreateNamedPipeW);HOOK(k,CreateNamedPipeA);HOOK(k,WaitNamedPipeW);HOOK(k,WaitNamedPipeA);HOOK(k,CreateMutexW);HOOK(k,CreateMutexA);HOOK(k,CreateFileMappingW);HOOK(k,OpenFileMappingW);HOOK(k,CreateProcessW);HOOK(k,CreateProcessA);
 auto ws=LoadLibraryW(L"ws2_32.dll");HOOK(ws,bind);HOOK(ws,sendto);HOOK(ws,recvfrom);HOOK(ws,connect);HOOK(ws,WSASendTo);HOOK(ws,gethostbyname);HOOK(ws,getaddrinfo);HOOK(ws,GetAddrInfoW);
 auto ip=LoadLibraryW(L"iphlpapi.dll");HOOK(ip,GetAdaptersInfo);HOOK(ip,GetAdaptersAddresses);
 auto user=LoadLibraryW(L"user32.dll");HOOK(user,GetForegroundWindow);HOOK(user,MessageBoxW);HOOK(user,MessageBoxA);
 const wchar_t* names[]={L"xinput1_4.dll",L"xinput1_3.dll",L"xinput9_1_0.dll",nullptr};auto test=env(L"SDS_XINPUT_TEST");if(!test.empty())names[3]=test.c_str();
 if(!coreMode||corePrivate)for(int i=0;i<4;i++){if(!names[i])continue;auto m=GetModuleHandleW(names[i]);if(!m)m=LoadLibraryExW(names[i],0,i==3?0:LOAD_LIBRARY_SEARCH_SYSTEM32);if(!m)continue;
  hook(m,"XInputGetState",statehooks[i],(void**)&states[i]);hook(m,"XInputGetKeystroke",keyhooks[i],(void**)&keys[i]);
  auto ex=GetProcAddress(m,(LPCSTR)100);if(ex&&ex!=GetProcAddress(m,"XInputGetState"))hook(m,(LPCSTR)100,exstatehooks[i],(void**)&exstates[i]);hook(m,"XInputGetCapabilities",caphooks[i],(void**)&caps[i]);hook(m,"XInputSetState",vibehooks[i],(void**)&vibes[i]);void* unused=nullptr;hook(m,"XInputEnable",enablehook,&unused);
 }
 if(MH_EnableHook(MH_ALL_HOOKS)!=MH_OK)return 2;
 logline(std::wstring(L"shim ready: role=")+(game?L"game":L"UI")+L" mode="+(coreMode?(corePrivate?L"core-input (original network, private pad 0)":L"core (original network/pad indices)"):(inputOnly?L"input only (original network, private pad 0)":L"native (private pad 0)"))+L" physical seat="+std::to_wstring(seat-1)+L" virtual IPv4="+(seat==1?L"127.0.0.2":L"127.0.0.3"));
 HANDLE ready=OpenEventW(EVENT_MODIFY_STATE,FALSE,readyname(GetCurrentProcessId()).c_str());if(ready){SetEvent(ready);CloseHandle(ready);}
 for(;;){Sleep(5000);logline(L"counters tx="+std::to_wstring(tx.load())+L" rx="+std::to_wstring(rx.load())+L" bind="+std::to_wstring(binds.load())+L" pad="+std::to_wstring(pads.load()));}
}
BOOL WINAPI DllMain(HINSTANCE module,DWORD why,LPVOID){if(why==DLL_PROCESS_ATTACH){DisableThreadLibraryCalls(module);HANDLE t=CreateThread(0,0,initialize,0,0,0);if(t)CloseHandle(t);}return TRUE;}


