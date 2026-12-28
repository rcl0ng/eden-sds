#include "sds_seats.h"
#include <cassert>
#include <iostream>
int main(){
 using namespace sds;SeatLedger seats;
 // Either device can start fresh; HTTP request order wins over RTSP order.
 seats.fresh();auto magmi=seats.reserve(1,"magmi"),odin=seats.reserve(2,"odin");
 assert(magmi.seat==1&&odin.seat==2);
 auto firstStream=seats.claim(2),secondStream=seats.claim(1);
 assert(firstStream.seat==2&&secondStream.seat==1);
 assert(firstStream.seat-1==1&&secondStream.seat-1==0);
 assert(seats.release(magmi)&&seats.release(odin));
 // Both disconnected, same session resumed P2 first: no promotion or swapping.
 auto odinResume=seats.reserve(3,"odin"),magmiResume=seats.reserve(4,"magmi");
 assert(odinResume.seat==2&&magmiResume.seat==1);
 assert(seats.claim(3).seat==2&&seats.claim(4).seat==1);
 assert(!seats.release(odin)); // late teardown must not release the resumed stream
 assert(!seats.reserve(5,"third"));
 // Explicit reset and a new starter clear previous identities.
 seats.end();assert(!seats.claim(3));seats.fresh();
 auto newOdin=seats.reserve(6,"odin"),newMagmi=seats.reserve(7,"magmi");
 assert(newOdin.seat==1&&newMagmi.seat==2);
 assert(seats.claim(6).seat==1&&seats.claim(7).seat==2);
 assert(!seats.release(magmiResume));assert(!seats.release(odinResume));
 assert(seats.release(newOdin));
 // Stale overlapping RTSP starts cannot take a reservation superseded by Resume.
 auto older=seats.reserve(8,"odin"),newer=seats.reserve(9,"odin");
 assert(!seats.claim(8));assert(seats.claim(9).serial==newer.serial);
 seats.end();assert(!seats.reserve(10,"odin"));
 for(int i=0;i<100;i++){seats.fresh();auto a=seats.reserve(100+i*2,i%2?"odin":"magmi");auto b=seats.reserve(101+i*2,i%2?"magmi":"odin");assert(a.seat==1&&b.seat==2);assert(seats.claim(101+i*2).seat==2);assert(seats.claim(100+i*2).seat==1);assert(seats.release(a)&&seats.release(b));}
 std::cout<<"Seat tests passed: both starter orders, reverse RTSP order, Resume, cancel/reset, late disconnect, stale requests, 100 restarts\n";
}
