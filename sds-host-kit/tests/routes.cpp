#include "sds_routes.h"
#include <cassert>
#include <iostream>
int main(){
 for(int p:{1,2}){
  auto seat=std::to_wstring(p);
  assert(sds::installedRole(L"emulators\\SDS-GB-P"+seat+L"\\Gearboy.exe")==p);
  assert(sds::installedRole(L"emulators\\SDS-LYNX-P"+seat+L"\\Gearlynx.exe")==p);
  assert(sds::installedRole(L"emulators\\SDS-GG-P"+seat+L"\\Gearsystem.exe")==p);
  assert(sds::installedRole(L"emulators\\SDS-PSP-P"+seat+L"\\PPSSPPWindows64.exe")==p);
  assert(sds::installedRole(L"emulators\\SDS-SWITCH-P"+seat+L"\\eden.exe")==p);
  assert(sds::installedRole(L"emulators\\SDS-XBOX-P"+seat+L"\\xemu.exe")==p);
  assert(sds::installedRole(L"emulators\\SDS-TEKNOPARROT-P"+seat+L"\\TeknoParrot\\TeknoModel2.exe")==p);
  assert(sds::installedRole(L"emulators\\SDS-TEKNOPARROT-P"+seat+L"\\TeknoParrotUi.exe")==-1);
  assert(sds::installedRole(L"emulators\\SDS-TEKNOPARROT-P"+seat+L"\\..\\TeknoModel2.exe")==-1);
 }
 assert(sds::installedRole(L"emulators\\SDS-TEKNOPARROT-P12\\TeknoModel2.exe")==-1);
 assert(sds::installedRole(L"emulators\\SDS-GB-P1\\Other.exe")==-1);
 std::cout << "SDS route contract passed\n";
}
