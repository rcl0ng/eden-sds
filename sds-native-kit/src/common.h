#pragma once
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <shellapi.h>
#include <string>
#include <vector>
#include <cwctype>
#include <cstdlib>
inline std::wstring env(const wchar_t* name){wchar_t b[32768];DWORD n=GetEnvironmentVariableW(name,b,32768);return n&&n<32768?std::wstring(b,n):L"";}
inline std::wstring lower(std::wstring x){for(auto& c:x)c=towlower(c);return x;}
inline std::string utf8(const std::wstring& x){int n=WideCharToMultiByte(CP_UTF8,0,x.c_str(),(int)x.size(),0,0,0,0);std::string s(n,0);WideCharToMultiByte(CP_UTF8,0,x.c_str(),(int)x.size(),s.data(),n,0,0);return s;}
inline std::wstring wide(const char* x){if(!x)return L"";int n=MultiByteToWideChar(CP_ACP,0,x,-1,0,0);std::wstring s(n,0);MultiByteToWideChar(CP_ACP,0,x,-1,s.data(),n);if(!s.empty())s.pop_back();return s;}
inline void logline(const std::wstring& message){auto p=env(L"SDS_NATIVE_LOG");if(p.empty())return;auto s=utf8(L"NativeLAN P"+env(L"SDS_NATIVE_SEAT")+L" PID="+std::to_wstring(GetCurrentProcessId())+L" tick="+std::to_wstring(GetTickCount64())+L" "+message+L"\r\n");HANDLE f=CreateFileW(p.c_str(),FILE_APPEND_DATA,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,0,OPEN_ALWAYS,FILE_ATTRIBUTE_NORMAL,0);if(f!=INVALID_HANDLE_VALUE){DWORD n;WriteFile(f,s.data(),(DWORD)s.size(),&n,0);CloseHandle(f);}}
inline std::wstring quote(const std::wstring& v){std::wstring out=L"\"";unsigned n=0;for(auto c:v){if(c==L'\\'){++n;continue;}if(c==L'\"'){out.append(n*2+1,L'\\');out+=c;n=0;continue;}out.append(n,L'\\');n=0;out+=c;}out.append(n*2,L'\\');return out+L"\"";}
inline std::wstring ownfile(){wchar_t p[32768];DWORD n=GetModuleFileNameW(0,p,32768);return std::wstring(p,n);}
inline std::wstring parentdir(const std::wstring& p){return p.substr(0,p.find_last_of(L"\\/"));}
inline bool under(const std::wstring& path,const std::wstring& base){auto a=lower(path),b=lower(base);if(b.empty())return false;if(b.back()!=L'\\')b+=L'\\';return a.rfind(b,0)==0;}
inline std::wstring readyname(DWORD pid){return L"Local\\SDS.Native.Ready."+std::to_wstring(pid);}
inline bool inject(HANDLE process,DWORD pid,const std::wstring& dll){
 HANDLE ready=CreateEventW(0,TRUE,FALSE,readyname(pid).c_str());if(!ready)return false;
 SIZE_T bytes=(dll.size()+1)*sizeof(wchar_t);auto mem=VirtualAllocEx(process,0,bytes,MEM_COMMIT|MEM_RESERVE,PAGE_READWRITE);bool ok=false;
 if(mem&&WriteProcessMemory(process,mem,dll.c_str(),bytes,0)){
  auto fn=(LPTHREAD_START_ROUTINE)GetProcAddress(GetModuleHandleW(L"kernel32.dll"),"LoadLibraryW");
  HANDLE thread=CreateRemoteThread(process,0,0,fn,mem,0,0);
  if(thread){if(WaitForSingleObject(thread,10000)==WAIT_OBJECT_0){DWORD code=0;GetExitCodeThread(thread,&code);ok=code!=0&&WaitForSingleObject(ready,10000)==WAIT_OBJECT_0;}CloseHandle(thread);}
 }
 // If the loader thread is stuck, caller terminates the owned suspended child.
 if(ok&&mem)VirtualFreeEx(process,mem,0,MEM_RELEASE);CloseHandle(ready);return ok;
}
