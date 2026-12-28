#include "common.h"
int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR,int){
 int count=0;auto a=CommandLineToArgvW(GetCommandLineW(),&count);if(count!=3)return 2;
 DWORD pid=wcstoul(a[1],0,10);auto dll=std::wstring(a[2]);LocalFree(a);
 HANDLE p=OpenProcess(PROCESS_CREATE_THREAD|PROCESS_QUERY_INFORMATION|PROCESS_VM_OPERATION|PROCESS_VM_WRITE|PROCESS_VM_READ|SYNCHRONIZE,FALSE,pid);if(!p)return 3;
 bool ok=inject(p,pid,dll);CloseHandle(p);return ok?0:4;
}
