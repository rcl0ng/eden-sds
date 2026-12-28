#include "../src/common.h"
#include <iphlpapi.h>
#include <winternl.h>
#include <xinput.h>
#include <fstream>
#include <thread>
#include <chrono>
#include <iostream>
static int fail(const std::string& m){logline(L"PROBE FAIL "+wide(m.c_str()));return 2;}
int wmain(int c,wchar_t** a){
 if(c==2&&std::wstring(a[1])==L"--list-network-interfaces"){std::cout<<"127.0.0.1 diagnostic fixture only\n";return 0;}
 if(c==3&&std::wstring(a[1])==L"ipc-child"){
  int seat=env(L"SDS_NATIVE_SEAT")==L"2"?2:1;
  auto m=OpenFileMappingA(FILE_MAP_READ,FALSE,"Local\\TeknoParrot-JVS-ANSI-Probe");
  if(!m)return fail("ANSI shared mapping open");auto v=(BYTE*)MapViewOfFile(m,FILE_MAP_READ,0,0,1);
  auto mutex=OpenMutexA(SYNCHRONIZE,FALSE,"Local\\TeknoParrot-JVS-ANSI-Mutex");
  auto event=OpenEventA(SYNCHRONIZE,FALSE,"Local\\TeknoParrot-JVS-ANSI-Event");
  bool ok=v&&v[0]==seat&&mutex&&event&&WaitForSingleObject(event,0)==WAIT_OBJECT_0;
  if(v)UnmapViewOfFile(v);CloseHandle(m);if(mutex)CloseHandle(mutex);if(event)CloseHandle(event);
  std::ofstream out(a[2]);out<<(ok?"PASS ANSI shared mapping/mutex/event":"FAIL ANSI private IPC");return ok?0:2;
 }
 if(c==3&&std::wstring(a[1])==L"handoff"){
  auto self=ownfile(),out=std::wstring(a[2])+L".child";auto command=quote(self)+L" hold "+quote(out);
  STARTUPINFOW si{sizeof(si)};PROCESS_INFORMATION pi{};
  if(!CreateProcessW(self.c_str(),command.data(),0,0,FALSE,0,0,0,&si,&pi))return fail("handoff child create");
  std::ofstream root(a[2]);root<<GetCurrentProcessId()<<" "<<pi.dwProcessId;root.close();CloseHandle(pi.hThread);CloseHandle(pi.hProcess);return 0;
 }
 if(c==3&&std::wstring(a[1])==L"hold"){
  std::ofstream out(a[2]);out<<GetCurrentProcessId();out.close();Sleep(30000);return 0;
 }
 if(c==3&&std::wstring(a[1])==L"child"){
  bool loaded=GetModuleHandleW(sizeof(void*)==8?L"NativeSeat64.dll":L"NativeSeat32.dll")!=0;
  std::ofstream out(a[2]);out<<(loaded?"child-injected":"NOT-injected");return loaded?0:1;
 }

 if(c==4&&std::wstring(a[1])==L"ui"){
  std::wstring root=a[2], result=a[3];
  for(int i=0;i<200&&GetFileAttributesW((root+L"\\other.pid").c_str())==INVALID_FILE_ATTRIBUTES;i++)Sleep(100);
  DWORD other=0,stock=0;{std::ifstream f(root+L"\\other.pid");f>>other;}{std::ifstream f(root+L"\\stock.pid");f>>stock;}
  if(!other||!stock)return fail("UI fixture PIDs missing");
  auto query=(LONG(NTAPI*)(ULONG,PVOID,ULONG,PULONG))GetProcAddress(GetModuleHandleW(L"ntdll.dll"),"NtQuerySystemInformation");
  std::vector<BYTE> b(4*1024*1024);ULONG n=0;if(query(5,b.data(),(ULONG)b.size(),&n)<0)return fail("UI process query");
  bool own=false,unrelated=false,peer=false;ULONG offset=0;
  for(;;){auto p=(SYSTEM_PROCESS_INFORMATION*)(b.data()+offset);DWORD id=(DWORD)(ULONG_PTR)p->UniqueProcessId;own|=id==GetCurrentProcessId();unrelated|=id==stock;peer|=id==other;if(!p->NextEntryOffset)break;offset+=p->NextEntryOffset;if(offset>=b.size())return fail("UI query bounds");}
  std::ofstream out(result);out<<(own&&unrelated&&!peer?"PASS UI own+stock visible other SDS UI excluded":"FAIL UI visibility");out.close();if(own&&unrelated&&!peer)Sleep(30000);return own&&unrelated&&!peer?0:2;
 }
 if(c==4&&(std::wstring(a[1])==L"input"||std::wstring(a[1])==L"core-input")){
  int seat=_wtoi(a[2]);auto fake=LoadLibraryW(env(L"SDS_XINPUT_TEST").c_str());
  auto get=(decltype(&XInputGetState))GetProcAddress(fake,"XInputGetState");
  auto ex=(decltype(&XInputGetState))GetProcAddress(fake,(LPCSTR)100);XINPUT_STATE state{};
  if(!get||get(0,&state)||state.dwPacketNumber!=99+seat||get(1,&state)!=ERROR_DEVICE_NOT_CONNECTED)return fail("input-only named pad route");
  if(!ex||ex(0,&state)||state.dwPacketNumber!=199+seat||ex(1,&state)!=ERROR_DEVICE_NOT_CONNECTED)return fail("input-only ordinal pad route");
  auto capsfn=(decltype(&XInputGetCapabilities))GetProcAddress(fake,"XInputGetCapabilities");XINPUT_CAPABILITIES capability{};if(!capsfn||capsfn(0,0,&capability)||capability.SubType!=seat-1||capsfn(1,0,&capability)!=ERROR_DEVICE_NOT_CONNECTED)return fail("private capabilities route");
  auto keyfn=(decltype(&XInputGetKeystroke))GetProcAddress(fake,"XInputGetKeystroke");XINPUT_KEYSTROKE key{};
  if(!keyfn||keyfn(0,0,&key)||key.UserIndex!=0||key.VirtualKey!=499+seat||keyfn(1,0,&key)!=ERROR_DEVICE_NOT_CONNECTED||keyfn(XUSER_INDEX_ANY,0,&key)||key.UserIndex!=0)return fail("private keystroke routing");
  WSADATA w{};WSAStartup(MAKEWORD(2,2),&w);auto sock=socket(AF_INET,SOCK_DGRAM,0);sockaddr_in addr{};addr.sin_family=AF_INET;
  if(bind(sock,(sockaddr*)&addr,sizeof(addr)))return fail("input-only bind");int len=sizeof(addr);getsockname(sock,(sockaddr*)&addr,&len);closesocket(sock);
  if(addr.sin_addr.s_addr!=INADDR_ANY)return fail("input-only changed network");
  auto test=socket(AF_INET,SOCK_DGRAM,0);sockaddr_in loop{};loop.sin_family=AF_INET;loop.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
  if(bind(test,(sockaddr*)&loop,sizeof(loop)))return fail("passive loopback bind");int n=sizeof(loop);getsockname(test,(sockaddr*)&loop,&n);DWORD ms=3000;setsockopt(test,SOL_SOCKET,SO_RCVTIMEO,(char*)&ms,sizeof(ms));
  if(sendto(test,"x",1,0,(sockaddr*)&loop,sizeof(loop))!=1)return fail("passive sendto");char payload[8]{};sockaddr_in from{};n=sizeof(from);
  if(recvfrom(test,payload,sizeof(payload),0,(sockaddr*)&from,&n)!=1||from.sin_addr.s_addr!=loop.sin_addr.s_addr)return fail("passive recvfrom original endpoint");
  if(sendto(test,"y",1,0,(sockaddr*)&loop,sizeof(loop))!=1)return fail("passive WSA send");WSABUF buf{sizeof(payload),payload};DWORD got=0,flags=0;n=sizeof(from);
  if(WSARecvFrom(test,&buf,1,&got,&flags,(sockaddr*)&from,&n,nullptr,nullptr)||got!=1||payload[0]!='y')return fail("passive WSARecvFrom");closesocket(test);
  std::ofstream out(a[3]);out<<"PASS input-only named+ordinal private pad; original network";return 0;
 }
 if(c==4&&std::wstring(a[1])==L"core"){
  auto fake=LoadLibraryW(env(L"SDS_XINPUT_TEST").c_str());auto get=(decltype(&XInputGetState))GetProcAddress(fake,"XInputGetState");XINPUT_STATE state{};
  if(!get||get(0,&state)||state.dwPacketNumber!=100||get(1,&state)||state.dwPacketNumber!=101)return fail("core pad indices changed");
  WSADATA w{};WSAStartup(MAKEWORD(2,2),&w);auto sock=socket(AF_INET,SOCK_DGRAM,0);sockaddr_in addr{};addr.sin_family=AF_INET;
  if(bind(sock,(sockaddr*)&addr,sizeof(addr)))return fail("core bind");int len=sizeof(addr);getsockname(sock,(sockaddr*)&addr,&len);closesocket(sock);
  if(addr.sin_addr.s_addr!=INADDR_ANY)return fail("core changed network");std::ofstream out(a[3]);out<<"PASS core original pads and network";return 0;
 }

 if(c<3)return 2;int seat=_wtoi(a[1]);auto result=std::wstring(a[2]);
 WSADATA data{};WSAStartup(MAKEWORD(2,2),&data);
 if(!GetModuleHandleW(sizeof(void*)==8?L"NativeSeat64.dll":L"NativeSeat32.dll"))return fail("shim missing");
 auto fake=LoadLibraryW(env(L"SDS_XINPUT_TEST").c_str());if(!fake)return fail("fixture missing");
 auto fn=(decltype(&XInputGetState))GetProcAddress(fake,"XInputGetState");auto cap=(decltype(&XInputGetCapabilities))GetProcAddress(fake,"XInputGetCapabilities");
 XINPUT_STATE state{};XINPUT_CAPABILITIES caps{};
 if(!fn||fn(0,&state)!=0||state.dwPacketNumber!=99+seat||fn(1,&state)!=ERROR_DEVICE_NOT_CONNECTED||!cap||cap(0,0,&caps)||caps.SubType!=seat-1)return fail("private pad mapping");
 HANDLE pipe=CreateNamedPipeW(L"\\\\.\\pipe\\TeknoParrotPipe-SDS-Probe",PIPE_ACCESS_DUPLEX|FILE_FLAG_FIRST_PIPE_INSTANCE,PIPE_TYPE_BYTE,1,32,32,0,0);if(pipe==INVALID_HANDLE_VALUE)return fail("pipe collision");
 SOCKET s=socket(AF_INET,SOCK_DGRAM,0);sockaddr_in bindaddr{};bindaddr.sin_family=AF_INET;bindaddr.sin_port=htons(42193);if(bind(s,(sockaddr*)&bindaddr,sizeof(bindaddr)))return fail("bind");
 int len=sizeof(bindaddr);getsockname(s,(sockaddr*)&bindaddr,&len);in_addr expected{};inet_pton(AF_INET,seat==1?"127.0.0.2":"127.0.0.3",&expected);if(bindaddr.sin_addr.s_addr!=expected.s_addr)return fail("virtual bind address");
 ULONG size=0;GetAdaptersInfo(nullptr,&size);std::vector<char> buffer(size);auto adapters=(IP_ADAPTER_INFO*)buffer.data();if(GetAdaptersInfo(adapters,&size)||std::string(adapters->IpAddressList.IpAddress.String)!=(seat==1?"127.0.0.2":"127.0.0.3"))return fail("adapter identity");
 if(adapters->AddressLength!=6||adapters->Address[0]!=2||adapters->Address[5]!=seat)return fail("unique cabinet MAC");
 DWORD timeout=15000;setsockopt(s,SOL_SOCKET,SO_RCVTIMEO,(char*)&timeout,sizeof(timeout));BOOL yes=TRUE;setsockopt(s,SOL_SOCKET,SO_BROADCAST,(char*)&yes,sizeof(yes));
 sockaddr_in dest{};dest.sin_family=AF_INET;dest.sin_port=htons(42193);dest.sin_addr.s_addr=INADDR_BROADCAST;
 if(seat==1){std::this_thread::sleep_for(std::chrono::seconds(2));if(sendto(s,"request",7,0,(sockaddr*)&dest,sizeof(dest))!=7)return fail("broadcast send");}
 char b[32]{};sockaddr_in peer{};int n=sizeof(peer);if(recvfrom(s,b,sizeof(b),0,(sockaddr*)&peer,&n)<0)return fail("UDP receive timeout");
 if(seat==2&&sendto(s,"reply",5,0,(sockaddr*)&peer,n)!=5)return fail("reply send");
 auto mapping=CreateFileMappingA(INVALID_HANDLE_VALUE,0,PAGE_READWRITE,0,16,"Local\\TeknoParrot-JVS-ANSI-Probe");
 auto mutex=CreateMutexA(0,FALSE,"Local\\TeknoParrot-JVS-ANSI-Mutex");auto event=CreateEventA(0,TRUE,TRUE,"Local\\TeknoParrot-JVS-ANSI-Event");
 if(!mapping||!mutex||!event)return fail("ANSI private objects create");auto view=(BYTE*)MapViewOfFile(mapping,FILE_MAP_WRITE,0,0,16);if(!view)return fail("ANSI mapping view");view[0]=(BYTE)seat;
 auto ipcchild=env(L"SDS_PROBE_CHILD");if(!ipcchild.empty()){
  auto output=result+L".ipc";auto cmd=quote(ipcchild)+L" ipc-child "+quote(output);STARTUPINFOW si{sizeof(si)};PROCESS_INFORMATION pi{};
  if(!CreateProcessW(ipcchild.c_str(),cmd.data(),0,0,FALSE,0,0,0,&si,&pi))return fail("ANSI IPC child create");
  WaitForSingleObject(pi.hProcess,15000);DWORD code=9;GetExitCodeProcess(pi.hProcess,&code);CloseHandle(pi.hThread);CloseHandle(pi.hProcess);if(code)return fail("ANSI IPC child verification");
 }
 UnmapViewOfFile(view);CloseHandle(mapping);CloseHandle(mutex);CloseHandle(event);
 auto child=env(L"SDS_PROBE_CHILD");if(!child.empty()){
  auto output=result+L".child";auto cmd=quote(child)+L" child "+quote(output);STARTUPINFOW si{sizeof(si)};PROCESS_INFORMATION pi{};
  if(!CreateProcessW(child.c_str(),cmd.data(),0,0,FALSE,0,0,0,&si,&pi))return fail("child create");
  WaitForSingleObject(pi.hProcess,15000);DWORD code=9;GetExitCodeProcess(pi.hProcess,&code);CloseHandle(pi.hThread);CloseHandle(pi.hProcess);if(code)return fail("cross-bitness child");
 }
 std::ofstream out(result);out<<"PASS seat="<<seat<<" private-pad pipe-namespace loopback-request-reply adapter-identity unique-MAC";out.close();
 CloseHandle(pipe);closesocket(s);return 0;
}


