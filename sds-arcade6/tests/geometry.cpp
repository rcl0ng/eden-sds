#include "../host/sds_geometry.h"
#include <cstdio>
#define CHECK(x) do{if(!(x)){std::printf("geometry failure line %d\n",__LINE__);return 1;}}while(0)
int main(){
 auto p1=sds::display_rect(2560,0,1),p2=sds::display_rect(2560,0,2);
 CHECK(p1.left==2560&&p1.right==4480&&p2.left==4480&&p2.right==6400);
 CHECK(p1.bottom==1080&&p2.bottom==1080&&p1.right<=p2.left);
 CHECK(sds::display_matches(p1,2560,0,1));
 RECT stale{2560,0,3840,720};CHECK(!sds::display_matches(stale,2560,0,1));
 auto negative=sds::display_rect(-100,200,2);CHECK(negative.left==1820&&negative.top==200&&negative.bottom==1280);
 std::puts("PASS: coordinated 1080p seat geometry, nonoverlap and stale 720p rejection");return 0;
}
