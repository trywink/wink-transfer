#include "include/wink_transfer.h"
#include <assert.h>
#include <string.h>
int main(void) {
 const uint8_t src[] = {1,2,3,4};
 WtBuffer packet={0}, main={0}, audio={0}; uint32_t kind=99;
 assert(wt_version()==1);
 assert(wt_pack(0,src,sizeof src,NULL,0,&packet)==0);
 assert(wt_unpack(packet.data,packet.len,&kind,&main,&audio)==0);
 assert(kind==0 && main.len==sizeof src && !memcmp(main.data,src,sizeof src));
 assert(audio.len==0);
 wt_free(&packet); wt_free(&main); wt_free(&audio); wt_free(&main); wt_free(NULL);
 assert(!main.data && !main.len);
 assert(wt_pack(0,NULL,1,NULL,0,&main)==1);
 assert(wt_unpack(NULL,0,NULL,&main,&audio)==1);
 return 0;
}
