#include <windows.h>
#include <xinput.h>
extern "C" DWORD WINAPI FixtureGetState(DWORD i,XINPUT_STATE* s){volatile DWORD salt=100;s->dwPacketNumber=salt+i;return ERROR_SUCCESS;}
extern "C" DWORD WINAPI FixtureGetCapabilities(DWORD i,DWORD,XINPUT_CAPABILITIES* c){ZeroMemory(c,sizeof(*c));c->Type=1;c->SubType=(BYTE)i;return ERROR_SUCCESS;}
extern "C" DWORD WINAPI FixtureSetState(DWORD,XINPUT_VIBRATION*){return ERROR_SUCCESS;}
extern "C" void WINAPI FixtureEnable(BOOL){}

extern "C" DWORD WINAPI FixtureGetStateEx(DWORD i,XINPUT_STATE* s){volatile DWORD salt=200;s->dwPacketNumber=salt+i;return ERROR_SUCCESS;}

extern "C" DWORD WINAPI FixtureGetKeystroke(DWORD i,DWORD,XINPUT_KEYSTROKE* k){ZeroMemory(k,sizeof(*k));k->UserIndex=(BYTE)i;k->VirtualKey=(WORD)(500+i);return ERROR_SUCCESS;}
