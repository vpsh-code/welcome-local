
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

extern void gru_step(size_t, size_t,
    const float *, const float *,
    const float *, const float *,
    const float *, float *);

extern void packed_gru_step(size_t, size_t,
    const float *, const float *,
    const uint8_t *, const uint8_t *,
    const float *, unsigned, unsigned, float *);

extern void grouped_linear(size_t, size_t, size_t,
    const float *, const float *, float *);

extern void conv(const float *, const float *,
    const float *, float *, const int32_t *);

static float sigmoid(float x) {
    if (x >= 0.0f)
        return 1.0f / (1.0f + expf(-x));
    float z = expf(x);
    return z / (1.0f + z);
}

typedef struct {
float v17_0[512];
float v18_0[512];
float v26_0[512];
float v27_0[512];
float v36_0[512];
float v44_0[512];
float v44_1[512];
float g44[512];
float v45_0[512];
float v53_0[512];
float v53_1[512];
float g53[512];
float v54_0[512];
float v55_0[512];
float v66_0[512];
float v67_0[512];
float v75_0[512];
float v76_0[512];
float v82_0[512];
float v83_0[512];
float v84_0[512];
float v85_0[512];
float v86_0[512];
float v103_0[1024];
float h103[512];
float v104_0[512];
float v105_0[512];
float v106_0[512];
float v107_0[512];
float v108_0[512];
float v109_0[512];
float v110_0[1024];
float v111_0[1024];
float v112_0[1024];
float v113_0[1024];
float v114_0[1024];
float v115_0[1024];
float v116_0[2048];
float v117_0[2048];
float v118_0[2048];
float v119_0[2048];
float v120_0[2048];
float v121_0[2048];
float v138_0[4096];
float h138[2048];
float v139_0[32];
float v140_0[32];
} erb_dec_state;

size_t erb_dec_size(void) {
    return sizeof(erb_dec_state);
}

void erb_dec_reset(void *state) {
    memset(state,0,sizeof(erb_dec_state));
}

void erb_dec_run(void *state,
                const unsigned char *weights,
                const float *const *in,
                float *const *out) {
    erb_dec_state *s=state;
/* 17: Reshape */
memcpy(s->v17_0,in[0],512*sizeof(float));
/* 18: Einsum */
grouped_linear(16,32,32,s->v17_0,((const float *)(weights+1797432)),s->v18_0);
/* 26: Reshape */
memcpy(s->v26_0,s->v18_0,512*sizeof(float));
/* 27: Relu */
for(size_t i=0;i<512;++i) s->v27_0[i]=fmaxf(s->v26_0[i],0.0f);
/* 36: Transpose */
for(size_t i=0;i<512;++i) s->v36_0[i]=s->v27_0[((i/512)%1)*512+((i/512)%1)*512+((i/1)%512)*1];
/* 44: GRU */

packed_gru_step(512,512,s->v36_0,s->g44,(weights+454840),(weights+897208),((const float *)(weights+1339576)),4,4,s->v44_0);

memcpy(s->g44,s->v44_0,512*sizeof(float));
memcpy(s->v44_1,s->v44_0,512*sizeof(float));

/* 45: Squeeze */
memcpy(s->v45_0,s->v44_0,512*sizeof(float));
/* 53: GRU */

packed_gru_step(512,512,s->v45_0,s->g53,(weights+1351888),(weights+144),((const float *)(weights+442512)),4,4,s->v53_0);

memcpy(s->g53,s->v53_0,512*sizeof(float));
memcpy(s->v53_1,s->v53_0,512*sizeof(float));

/* 54: Squeeze */
memcpy(s->v54_0,s->v53_0,512*sizeof(float));
/* 55: Transpose */
for(size_t i=0;i<512;++i) s->v55_0[i]=s->v54_0[((i/512)%1)*512+((i/512)%1)*512+((i/1)%512)*1];
/* 66: Reshape */
memcpy(s->v66_0,s->v55_0,512*sizeof(float));
/* 67: Einsum */
grouped_linear(16,32,32,s->v66_0,((const float *)(weights+1862968)),s->v67_0);
/* 75: Reshape */
memcpy(s->v75_0,s->v67_0,512*sizeof(float));
/* 76: Relu */
for(size_t i=0;i<512;++i) s->v76_0[i]=fmaxf(s->v75_0[i],0.0f);
/* 82: Reshape */
memcpy(s->v82_0,s->v76_0,512*sizeof(float));
/* 83: Transpose */
for(size_t i=0;i<512;++i) s->v83_0[i]=s->v82_0[((i/512)%1)*512+((i/8)%64)*1+((i/8)%1)*512+((i/1)%8)*64];
/* 84: Conv */
const int32_t d84[14]={64,1,8,64,1,1,64,1,1,0,0,1,8,0};
conv(in[1],((const float *)(weights+1928504)),((const float *)(weights+1928760)),s->v84_0,d84);
/* 85: Relu */
for(size_t i=0;i<512;++i) s->v85_0[i]=fmaxf(s->v84_0[i],0.0f);
/* 86: Add */
for(size_t i=0;i<512;++i) s->v86_0[i]=s->v85_0[((i/8)%64)*8+((i/1)%8)*1]+s->v83_0[((i/8)%64)*8+((i/1)%8)*1];
/* 103: Pad */

for(size_t c=0;c<64;++c) {
    float *h=s->h103+c*8;
    float *p=s->v103_0+c*16;

    memcpy(p,h,8*sizeof(float));
    memcpy(p+8,
           s->v86_0+c*8,8*sizeof(float));

    memmove(h,p+8,
            8*sizeof(float));
}

/* 104: Conv */
const float zero104[64]={0};
const int32_t d104[14]={64,2,8,64,2,3,64,1,1,0,1,1,8,0};
conv(s->v103_0,((const float *)(weights+1795896)),zero104,s->v104_0,d104);
/* 105: Conv */
const int32_t d105[14]={64,1,8,64,1,1,1,1,1,0,0,1,8,0};
conv(s->v104_0,((const float *)(weights+1929016)),((const float *)(weights+1945400)),s->v105_0,d105);
/* 106: Relu */
for(size_t i=0;i<512;++i) s->v106_0[i]=fmaxf(s->v105_0[i],0.0f);
/* 107: Conv */
const int32_t d107[14]={64,1,8,64,1,1,64,1,1,0,0,1,8,0};
conv(in[2],((const float *)(weights+1945656)),((const float *)(weights+1945912)),s->v107_0,d107);
/* 108: Relu */
for(size_t i=0;i<512;++i) s->v108_0[i]=fmaxf(s->v107_0[i],0.0f);
/* 109: Add */
for(size_t i=0;i<512;++i) s->v109_0[i]=s->v108_0[((i/8)%64)*8+((i/1)%8)*1]+s->v106_0[((i/8)%64)*8+((i/1)%8)*1];
/* 110: ConvTranspose */
const float zero110[64]={0};
const int32_t d110[14]={64,1,8,64,1,3,64,1,2,0,1,1,16,1};
conv(s->v109_0,((const float *)(weights+1795128)),zero110,s->v110_0,d110);
/* 111: Conv */
const int32_t d111[14]={64,1,16,64,1,1,1,1,1,0,0,1,16,0};
conv(s->v110_0,((const float *)(weights+1946168)),((const float *)(weights+1962552)),s->v111_0,d111);
/* 112: Relu */
for(size_t i=0;i<1024;++i) s->v112_0[i]=fmaxf(s->v111_0[i],0.0f);
/* 113: Conv */
const int32_t d113[14]={64,1,16,64,1,1,64,1,1,0,0,1,16,0};
conv(in[3],((const float *)(weights+1962808)),((const float *)(weights+1963064)),s->v113_0,d113);
/* 114: Relu */
for(size_t i=0;i<1024;++i) s->v114_0[i]=fmaxf(s->v113_0[i],0.0f);
/* 115: Add */
for(size_t i=0;i<1024;++i) s->v115_0[i]=s->v114_0[((i/16)%64)*16+((i/1)%16)*1]+s->v112_0[((i/16)%64)*16+((i/1)%16)*1];
/* 116: ConvTranspose */
const float zero116[64]={0};
const int32_t d116[14]={64,1,16,64,1,3,64,1,2,0,1,1,32,1};
conv(s->v115_0,((const float *)(weights+1794360)),zero116,s->v116_0,d116);
/* 117: Conv */
const int32_t d117[14]={64,1,32,64,1,1,1,1,1,0,0,1,32,0};
conv(s->v116_0,((const float *)(weights+1963320)),((const float *)(weights+1979704)),s->v117_0,d117);
/* 118: Relu */
for(size_t i=0;i<2048;++i) s->v118_0[i]=fmaxf(s->v117_0[i],0.0f);
/* 119: Conv */
const int32_t d119[14]={64,1,32,64,1,1,64,1,1,0,0,1,32,0};
conv(in[4],((const float *)(weights+1979960)),((const float *)(weights+1980216)),s->v119_0,d119);
/* 120: Relu */
for(size_t i=0;i<2048;++i) s->v120_0[i]=fmaxf(s->v119_0[i],0.0f);
/* 121: Add */
for(size_t i=0;i<2048;++i) s->v121_0[i]=s->v120_0[((i/32)%64)*32+((i/1)%32)*1]+s->v118_0[((i/32)%64)*32+((i/1)%32)*1];
/* 138: Pad */

for(size_t c=0;c<64;++c) {
    float *h=s->h138+c*32;
    float *p=s->v138_0+c*64;

    memcpy(p,h,32*sizeof(float));
    memcpy(p+32,
           s->v121_0+c*32,32*sizeof(float));

    memmove(h,p+32,
            32*sizeof(float));
}

/* 139: Conv */
const int32_t d139[14]={64,2,32,1,2,3,1,1,1,0,1,1,32,0};
conv(s->v138_0,((const float *)(weights+1980472)),((const float *)(weights+1982008)),s->v139_0,d139);
/* 140: Sigmoid */
for(size_t i=0;i<32;++i) s->v140_0[i]=sigmoid(s->v139_0[i]);
memcpy(out[0],s->v140_0,32*sizeof(float));
}
