#pragma once
#include <cstdint>
namespace sds {
struct ReleaseGate {
 bool waiting=false;
 void arm(){waiting=true;}
 bool accept(std::uint32_t buttons){if(!waiting)return true;if(buttons==0)waiting=false;return false;}
};
}
