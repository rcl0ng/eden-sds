#pragma once
#include <windows.h>
#include <string>
#include <fstream>
namespace sds {
inline int installedRole(const std::wstring &relative) {
  static const struct {const wchar_t* folder;const wchar_t* exe;} targets[]={
    {L"PSP",L"PPSSPPWindows64.exe"},{L"PS1",L"duckstation-qt-x64-ReleaseLTCG.exe"},
    {L"DC",L"flycast.exe"},{L"GC",L"Dolphin.exe"},{L"PS2",L"pcsx2-qt.exe"},
    {L"PS2",L"pcsx2.exe"},{L"PS3",L"rpcs3.exe"},{L"XBOX",L"xemu.exe"},
    {L"X360",L"xenia_canary_netplay.exe"},{L"X360",L"xenia_canary.exe"},{L"X360",L"xenia.exe"},
    {L"SWITCH",L"eden.exe"},{L"SWITCH2",L"mkw.exe"},
    {L"GB",L"Gearboy.exe"},{L"LYNX",L"Gearlynx.exe"},{L"GG",L"Gearsystem.exe"}};
  for(auto &t:targets)for(int p:{1,2}){
    std::wstring expected=std::wstring(L"emulators\\SDS-")+t.folder+L"-P"+std::to_wstring(p)+L"\\"+t.exe;
    if(!_wcsicmp(relative.c_str(),expected.c_str()))return p;
  }
  // TeknoParrot puts its game cores in version-dependent subdirectories.
  // Require the seat folder boundary and an approved core leaf; never its UI.
  static const wchar_t* arcade[]={L"TeknoModel1.exe",L"TeknoModel2.exe",
    L"TeknoVUnit.exe",L"TeknoZeus.exe",L"TeknoVegas.exe"};
  for(int p:{1,2}){
    std::wstring prefix=L"emulators\\SDS-TEKNOPARROT-P"+std::to_wstring(p)+L"\\";
    if(relative.size()<=prefix.size() || _wcsnicmp(relative.c_str(),prefix.c_str(),prefix.size()))continue;
    auto tail=relative.substr(prefix.size());
    if(tail.find(L"..")!=std::wstring::npos || tail.find(L':')!=std::wstring::npos)continue;
    auto slash=tail.find_last_of(L'\\');
    auto leaf=tail.substr(slash==std::wstring::npos?0:slash+1);
    for(auto exe:arcade)if(!_wcsicmp(leaf.c_str(),exe))return p;
    DWORD root=0;std::ifstream("config/p"+std::to_string(p)+".native.active")>>root;
    if(root && tail.size()>4 && !_wcsicmp(tail.c_str()+tail.size()-4,L".exe"))return p;
  }
  return -1;
}
inline bool playerProcess(int p,DWORD pid){
  DWORD owned=0;
  std::ifstream("config/p"+std::to_string(p)+".pid")>>owned;
  return owned&&owned==pid;
}
inline DWORD audioTarget(int p){
  DWORD native=0,audio=0;std::ifstream("config/p"+std::to_string(p)+".native.active")>>native;
  std::ifstream("config/p"+std::to_string(p)+".audio.pid")>>audio;
  if(native && native==audio){
    HANDLE process=OpenProcess(SYNCHRONIZE,FALSE,native);
    if(process){bool alive=WaitForSingleObject(process,0)==WAIT_TIMEOUT;CloseHandle(process);if(alive)return audio;}
  }
  DWORD pid=0;std::ifstream("config/p"+std::to_string(p)+".pid")>>pid;return pid;
}
inline bool audioProcess(int p,DWORD pid){return pid && audioTarget(p)==pid;}
inline int absoluteRole(const wchar_t *path) {
  wchar_t file[2048]{};auto n=GetModuleFileNameW(nullptr,file,2048);
  if(!n||n>=2048)return -1;
  std::wstring base(file,n);
  auto a=base.find_last_of(L'\\');if(!a||a==std::wstring::npos)return -1;
  auto b=base.find_last_of(L'\\',a-1);if(b==std::wstring::npos||b<3)return -1;
  base.resize(b+1);
  return _wcsnicmp(path,base.c_str(),base.size())?-1:installedRole(path+base.size());
}
}

