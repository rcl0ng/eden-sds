#pragma once
#include <windows.h>
namespace sds {
inline constexpr LONG display_width=1920,display_height=1080;
inline RECT display_rect(LONG physical_right,LONG y,int seat){LONG x=physical_right+(seat-1)*display_width;return {x,y,x+display_width,y+display_height};}
inline bool display_matches(const RECT &r,LONG physical_right,LONG y,int seat){auto t=display_rect(physical_right,y,seat);return r.left==t.left&&r.top==t.top&&r.right==t.right&&r.bottom==t.bottom;}
}
