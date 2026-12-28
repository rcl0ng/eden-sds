#pragma once
#include <array>
#include <cstdint>
#include <map>
#include <string>
namespace sds {
struct SeatLease {int seat=0;std::uint64_t epoch=0,serial=0;explicit operator bool()const{return seat>=1&&seat<=2&&epoch&&serial;}};
// Lifecycle model; callers serialize it with the SDS routing mutex.
class SeatLedger {
 struct Seat {std::string client;bool online=false;std::uint64_t pending=0,active=0;};
 std::array<Seat,2> seats{};std::map<std::uint32_t,SeatLease> requests;
 std::uint64_t generation=0,sequence=0;bool session=false;
 public:
 std::uint64_t epoch()const{return generation;}
 void end(){++generation;session=false;seats={};requests.clear();}
 void fresh(){end();session=true;}
 SeatLease reserve(std::uint32_t request,const std::string& id){
  if(!session||id.empty())return {};
  int i=seats[0].client==id?0:seats[1].client==id?1:seats[0].client.empty()?0:seats[1].client.empty()?1:2;
  if(i==2)return {};
  auto& s=seats[i];s.client=id;s.pending=++sequence;
  SeatLease lease{i+1,generation,s.pending};requests[request]=lease;
  while(requests.size()>256)requests.erase(requests.begin());return lease;
 }
 SeatLease claim(std::uint32_t request){
  auto it=requests.find(request);if(it==requests.end())return {};
  auto lease=it->second;requests.erase(it);
  if(!lease||lease.epoch!=generation)return {};
  auto& s=seats[lease.seat-1];if(s.online||s.pending!=lease.serial)return {};
  s.online=true;s.active=lease.serial;return lease;
 }
 bool release(SeatLease lease){
  if(!lease||lease.epoch!=generation)return false;
  auto& s=seats[lease.seat-1];if(!s.online||s.active!=lease.serial)return false;
  s.online=false;return true;
 }
};
}
