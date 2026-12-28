#include <windows.h>
#include <xinput.h>
extern "C" DWORD WINAPI XInputGetState(DWORD i,XINPUT_STATE* s){volatile DWORD salt=100;s->dwPacketNumber=salt+i;return ERROR_SUCCESS;}
extern "C" DWORD WINAPI XInputGetCapabilities(DWORD i,DWORD,XINPUT_CAPABILITIES* c){ZeroMemory(c,sizeof(*c));c->Type=1;c->SubType=(BYTE)i;return ERROR_SUCCESS;}
extern "C" DWORD WINAPI XInputSetState(DWORD,XINPUT_VIBRATION*){return ERROR_SUCCESS;}
extern "C" void WINAPI XInputEnable(BOOL){}
