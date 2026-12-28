#include "sds_routes.h"
#include <cassert>
#include <iostream>
#include <filesystem>
int main(){
 DWORD nativePid=GetCurrentProcessId();
 std::filesystem::create_directory("config");
 for(int p:{1,2}){
  auto seat=std::to_wstring(p);auto prefix=L"emulators\\SDS-TEKNOPARROT-P"+seat+L"\\";
  auto stem="config/p"+std::to_string(p);
  assert(sds::installedRole(L"emulators\\SDS-GB-P"+seat+L"\\Gearboy.exe")==p);
  assert(sds::installedRole(L"emulators\\SDS-PSP-P"+seat+L"\\PPSSPPWindows64.exe")==p);
  assert(sds::installedRole(L"emulators\\SDS-SWITCH-P"+seat+L"\\eden.exe")==p);
  assert(sds::installedRole(L"emulators\\SDS-XBOX-P"+seat+L"\\xemu.exe")==p);
  assert(sds::installedRole(prefix+L"TeknoParrot\\TeknoModel2.exe")==p);
  assert(sds::installedRole(prefix+L"TeknoParrotUi.exe")==-1);
  {std::ofstream(stem+".pid")<<100+p;}
  assert(sds::playerProcess(p,100+p));assert(!sds::playerProcess(p,900));
  assert(sds::audioTarget(p)==100+p);
  {std::ofstream(stem+".native.active")<<nativePid;std::ofstream(stem+".audio.pid")<<nativePid;}
  assert(sds::installedRole(prefix+L"Games\\SSASR\\game.exe")==p);
  assert(sds::installedRole(prefix+L"TeknoParrotUi.exe")==p);
  assert(sds::installedRole(prefix+L"..\\game.exe")==-1);
  assert(sds::audioTarget(p)==nativePid);assert(sds::audioProcess(p,nativePid));assert(!sds::playerProcess(p,nativePid));
  {std::ofstream(stem+".audio.pid")<<999;}
  assert(sds::audioTarget(p)==100+p);
  {std::ofstream(stem+".native.active")<<0x7fffffff;std::ofstream(stem+".audio.pid")<<0x7fffffff;}
  assert(sds::audioTarget(p)==100+p); // stale native markers cannot steal a later core capture.
  for(auto suffix:{".pid",".native.active",".audio.pid"})std::filesystem::remove(stem+suffix);
  assert(sds::installedRole(prefix+L"Games\\SSASR\\game.exe")==-1);
 }
 assert(sds::installedRole(L"emulators\\SDS-TEKNOPARROT-P12\\game.exe")==-1);
 std::cout<<"Native and original seat routing, audio tree and cleanup contracts passed\n";
}

