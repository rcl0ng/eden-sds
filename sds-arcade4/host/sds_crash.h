#pragma once
#ifdef _WIN32
#include <windows.h>
#include <dbghelp.h>
#include <atomic>
#include <string>
#include <cstdio>
namespace sds_crash {
inline std::atomic<bool> writing{false};
inline void capture(EXCEPTION_POINTERS* exception,const char* reason){
 if(writing.exchange(true))return;
 CreateDirectoryW(L"config",nullptr);CreateDirectoryW(L"config\\crash-dumps",nullptr);
 SYSTEMTIME t{};GetLocalTime(&t);wchar_t stem[260];
 swprintf(stem,260,L"config\\crash-dumps\\SDS-%04u%02u%02u-%02u%02u%02u-%lu",t.wYear,t.wMonth,t.wDay,t.wHour,t.wMinute,t.wSecond,GetCurrentProcessId());
 std::wstring dump=std::wstring(stem)+L".dmp",meta=std::wstring(stem)+L".txt";
 HANDLE f=CreateFileW(dump.c_str(),GENERIC_WRITE,FILE_SHARE_READ,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
 DWORD error=GetLastError();BOOL ok=FALSE;
 MINIDUMP_EXCEPTION_INFORMATION info{GetCurrentThreadId(),exception,FALSE};
 if(f!=INVALID_HANDLE_VALUE){ok=MiniDumpWriteDump(GetCurrentProcess(),GetCurrentProcessId(),f,(MINIDUMP_TYPE)(MiniDumpNormal|MiniDumpWithThreadInfo|MiniDumpWithUnloadedModules),exception?&info:nullptr,nullptr,nullptr);error=ok?0:GetLastError();FlushFileBuffers(f);CloseHandle(f);}
 f=CreateFileW(meta.c_str(),GENERIC_WRITE,FILE_SHARE_READ,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
 if(f!=INVALID_HANDLE_VALUE){char text[512];int n=snprintf(text,sizeof(text),"SDS crash capture reason=%s pid=%lu tid=%lu exception=0x%08lx dump-ok=%d winerror=%lu\r\n",reason,GetCurrentProcessId(),GetCurrentThreadId(),exception?exception->ExceptionRecord->ExceptionCode:0,ok,error);DWORD done;WriteFile(f,text,(DWORD)n,&done,nullptr);FlushFileBuffers(f);CloseHandle(f);}
}
inline LONG WINAPI unhandled(EXCEPTION_POINTERS* info){capture(info,"unhandled exception");return EXCEPTION_CONTINUE_SEARCH;}
inline void watchdog(){CONTEXT context{};RtlCaptureContext(&context);EXCEPTION_RECORD record{};record.ExceptionCode=EXCEPTION_BREAKPOINT;record.ExceptionAddress=(PVOID)context.Rip;EXCEPTION_POINTERS info{&record,&context};capture(&info,"watchdog/debug trap");}
struct Install {Install(){SetUnhandledExceptionFilter(unhandled);}};
inline Install install;
}
#endif
