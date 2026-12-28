#include "../host/sds_release_gate.h"
#include <stdexcept>
#define CHECK(x) if(!(x))throw std::runtime_error("release gate")
int main(){sds::ReleaseGate g;CHECK(g.accept(0x1000));g.arm();CHECK(!g.accept(0x30));CHECK(!g.accept(0x10));CHECK(!g.accept(0));CHECK(g.accept(0x1000));for(int i=0;i<100;i++){g.arm();CHECK(!g.accept(0));CHECK(g.accept(1));}}
