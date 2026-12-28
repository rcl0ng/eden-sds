#include "../host/sds_crash.h"
#include <filesystem>
#include <fstream>
int main(){CreateDirectoryW(L"config",nullptr);sds_crash::watchdog();for(auto &entry:std::filesystem::directory_iterator("config/crash-dumps"))if(entry.path().extension()==".dmp"){std::ifstream f(entry.path(),std::ios::binary);char sig[4]{};f.read(sig,4);if(std::string(sig,4)=="MDMP")return 0;}return 2;}
