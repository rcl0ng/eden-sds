#include "../src/common.h"
#include <iphlpapi.h>
#include <xinput.h>
#include <fstream>
#include <thread>
#include <chrono>
static int fail(const std::string& m){logline(L"PROBE FAIL "+wide(m.c_str()));return 2;}
int wmain(int c,wchar_t** a){
 if(c==3&&std::wstring(a[1])==L"hold"){
  std::ofstream out(a[2]);out<<GetCurrentProcessId();out.close();Sleep(30000);return 0;
 }
 if(c==3&&std::wstring(a[1])==L"child"){
  bool loaded=GetModuleHandleW(sizeof(void*)==8?L"NativeSeat64.dll":L"NativeSeat32.dll")!=0;
  std::ofstream out(a[2]);out<<(loaded?"child-injected":"NOT-injected");return loaded?0:1;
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
 auto child=env(L"SDS_PROBE_CHILD");if(!child.empty()){
  auto output=result+L".child";auto cmd=quote(child)+L" child "+quote(output);STARTUPINFOW si{sizeof(si)};PROCESS_INFORMATION pi{};
  if(!CreateProcessW(child.c_str(),cmd.data(),0,0,FALSE,0,0,0,&si,&pi))return fail("child create");
  WaitForSingleObject(pi.hProcess,15000);DWORD code=9;GetExitCodeProcess(pi.hProcess,&code);CloseHandle(pi.hThread);CloseHandle(pi.hProcess);if(code)return fail("cross-bitness child");
 }
 std::ofstream out(result);out<<"PASS seat="<<seat<<" private-pad pipe-namespace loopback-request-reply adapter-identity unique-MAC";out.close();
 CloseHandle(pipe);closesocket(s);return 0;
}

