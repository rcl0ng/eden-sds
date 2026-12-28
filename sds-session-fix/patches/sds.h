#pragma once
#include <string>
#include "sds_seats.h"
#include <vector>
namespace sds {
  /// Acquire an active seat for a paired, authenticated LAN connection.
  void fresh();
  void end(const char* reason);
  bool reserve(std::uint32_t request,const std::string& identity);
  SeatLease claim(std::uint32_t request);
  /// Preserve the seat across a disconnect; clear only at explicit session end.
  void release(SeatLease lease);
  /// Allocate both virtual screens together to avoid DXGI resets mid-stream.
  bool prepare();
  /// Release only the screens this host allocated.
  void cleanup();
  /// Resolve a seat to its virtual monitor.
  std::string monitor(int seat);
  /// Set worker-local audio identity.
  extern thread_local int player;
  /// Capture stereo frames from a single PPSSPP process tree.
  void samples(std::vector<float>& buffer);
}
