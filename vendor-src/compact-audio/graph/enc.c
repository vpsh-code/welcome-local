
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
float v16_0[96];
float h16[64];
float v17_0[2048];
float v18_0[2048];
float v35_0[4096];
float h35[2048];
float v36_0[1024];
float v37_0[1024];
float v38_0[1024];
float v55_0[2048];
float h55[1024];
float v56_0[512];
float v57_0[512];
float v58_0[512];
float v75_0[1024];
float h75[512];
float v76_0[512];
float v77_0[512];
float v78_0[512];
float v95_0[576];
float h95[384];
float v96_0[6144];
float v97_0[6144];
float v98_0[6144];
float v115_0[12288];
float h115[6144];
float v116_0[3072];
float v117_0[3072];
float v118_0[3072];
float v119_0[3072];
float v127_0[3072];
float v138_0[3072];
float v139_0[512];
float v147_0[512];
float v148_0[512];
float v149_0[512];
float v157_0[512];
float v158_0[512];
float v169_0[512];
float v170_0[512];
float v178_0[512];
float v179_0[512];
float v188_0[512];
float v192_0[512];
float v192_1[512];
float g192[512];
float v193_0[512];
float v194_0[512];
float v205_0[512];
float v206_0[512];
float v214_0[512];
float v215_0[512];
float v216_0[1];
float v217_0[1];
float v218_0[1];
float v220_0[1];
float v222_0[1];
} enc_state;

size_t enc_size(void) {
    return sizeof(enc_state);
}

void enc_reset(void *state) {
    memset(state,0,sizeof(enc_state));
}

void enc_run(void *state,
                const unsigned char *weights,
                const float *const *in,
                float *const *out) {
    enc_state *s=state;
/* 16: Pad */

for(size_t c=0;c<1;++c) {
    float *h=s->h16+c*64;
    float *p=s->v16_0+c*96;

    memcpy(p,h,64*sizeof(float));
    memcpy(p+64,
           in[0]+c*32,32*sizeof(float));

    memmove(h,p+32,
            64*sizeof(float));
}

/* 17: Conv */
const int32_t d17[14]={1,3,32,64,3,3,1,1,1,0,1,1,32,0};
conv(s->v16_0,((const float *)(weights+2020236)),((const float *)(weights+2022540)),s->v17_0,d17);
/* 18: Relu */
for(size_t i=0;i<2048;++i) s->v18_0[i]=fmaxf(s->v17_0[i],0.0f);
/* 35: Pad */

for(size_t c=0;c<64;++c) {
    float *h=s->h35+c*32;
    float *p=s->v35_0+c*64;

    memcpy(p,h,32*sizeof(float));
    memcpy(p+32,
           s->v18_0+c*32,32*sizeof(float));

    memmove(h,p+32,
            32*sizeof(float));
}

/* 36: Conv */
const float zero36[64]={0};
const int32_t d36[14]={64,2,32,64,2,3,64,1,2,0,1,1,16,0};
conv(s->v35_0,((const float *)(weights+2015624)),zero36,s->v36_0,d36);
/* 37: Conv */
const int32_t d37[14]={64,1,16,64,1,1,1,1,1,0,0,1,16,0};
conv(s->v36_0,((const float *)(weights+2022796)),((const float *)(weights+2039180)),s->v37_0,d37);
/* 38: Relu */
for(size_t i=0;i<1024;++i) s->v38_0[i]=fmaxf(s->v37_0[i],0.0f);
/* 55: Pad */

for(size_t c=0;c<64;++c) {
    float *h=s->h55+c*16;
    float *p=s->v55_0+c*32;

    memcpy(p,h,16*sizeof(float));
    memcpy(p+16,
           s->v38_0+c*16,16*sizeof(float));

    memmove(h,p+16,
            16*sizeof(float));
}

/* 56: Conv */
const float zero56[64]={0};
const int32_t d56[14]={64,2,16,64,2,3,64,1,2,0,1,1,8,0};
conv(s->v55_0,((const float *)(weights+2017160)),zero56,s->v56_0,d56);
/* 57: Conv */
const int32_t d57[14]={64,1,8,64,1,1,1,1,1,0,0,1,8,0};
conv(s->v56_0,((const float *)(weights+2039436)),((const float *)(weights+2055820)),s->v57_0,d57);
/* 58: Relu */
for(size_t i=0;i<512;++i) s->v58_0[i]=fmaxf(s->v57_0[i],0.0f);
/* 75: Pad */

for(size_t c=0;c<64;++c) {
    float *h=s->h75+c*8;
    float *p=s->v75_0+c*16;

    memcpy(p,h,8*sizeof(float));
    memcpy(p+8,
           s->v58_0+c*8,8*sizeof(float));

    memmove(h,p+8,
            8*sizeof(float));
}

/* 76: Conv */
const float zero76[64]={0};
const int32_t d76[14]={64,2,8,64,2,3,64,1,1,0,1,1,8,0};
conv(s->v75_0,((const float *)(weights+2018696)),zero76,s->v76_0,d76);
/* 77: Conv */
const int32_t d77[14]={64,1,8,64,1,1,1,1,1,0,0,1,8,0};
conv(s->v76_0,((const float *)(weights+2056076)),((const float *)(weights+2072460)),s->v77_0,d77);
/* 78: Relu */
for(size_t i=0;i<512;++i) s->v78_0[i]=fmaxf(s->v77_0[i],0.0f);
/* 95: Pad */

for(size_t c=0;c<2;++c) {
    float *h=s->h95+c*192;
    float *p=s->v95_0+c*288;

    memcpy(p,h,192*sizeof(float));
    memcpy(p+192,
           in[1]+c*96,96*sizeof(float));

    memmove(h,p+96,
            192*sizeof(float));
}

/* 96: Conv */
const float zero96[64]={0};
const int32_t d96[14]={2,3,96,64,3,3,2,1,1,0,1,1,96,0};
conv(s->v95_0,((const float *)(weights+1487496)),zero96,s->v96_0,d96);
/* 97: Conv */
const int32_t d97[14]={64,1,96,64,1,1,1,1,1,0,0,1,96,0};
conv(s->v96_0,((const float *)(weights+2072716)),((const float *)(weights+2089100)),s->v97_0,d97);
/* 98: Relu */
for(size_t i=0;i<6144;++i) s->v98_0[i]=fmaxf(s->v97_0[i],0.0f);
/* 115: Pad */

for(size_t c=0;c<64;++c) {
    float *h=s->h115+c*96;
    float *p=s->v115_0+c*192;

    memcpy(p,h,96*sizeof(float));
    memcpy(p+96,
           s->v98_0+c*96,96*sizeof(float));

    memmove(h,p+96,
            96*sizeof(float));
}

/* 116: Conv */
const float zero116[64]={0};
const int32_t d116[14]={64,2,96,64,2,3,64,1,2,0,1,1,48,0};
conv(s->v115_0,((const float *)(weights+1489800)),zero116,s->v116_0,d116);
/* 117: Conv */
const int32_t d117[14]={64,1,48,64,1,1,1,1,1,0,0,1,48,0};
conv(s->v116_0,((const float *)(weights+2089356)),((const float *)(weights+2105740)),s->v117_0,d117);
/* 118: Relu */
for(size_t i=0;i<3072;++i) s->v118_0[i]=fmaxf(s->v117_0[i],0.0f);
/* 119: Transpose */
for(size_t i=0;i<3072;++i) s->v119_0[i]=s->v118_0[((i/3072)%1)*3072+((i/3072)%1)*48+((i/64)%48)*1+((i/1)%64)*48];
/* 127: Reshape */
memcpy(s->v127_0,s->v119_0,3072*sizeof(float));
/* 138: Reshape */
memcpy(s->v138_0,s->v127_0,3072*sizeof(float));
/* 139: Einsum */
grouped_linear(16,192,32,s->v138_0,((const float *)(weights+1491336)),s->v139_0);
/* 147: Reshape */
memcpy(s->v147_0,s->v139_0,512*sizeof(float));
/* 148: Relu */
for(size_t i=0;i<512;++i) s->v148_0[i]=fmaxf(s->v147_0[i],0.0f);
/* 149: Transpose */
for(size_t i=0;i<512;++i) s->v149_0[i]=s->v78_0[((i/512)%1)*512+((i/512)%1)*8+((i/64)%8)*1+((i/1)%64)*8];
/* 157: Reshape */
memcpy(s->v157_0,s->v149_0,512*sizeof(float));
/* 158: Add */
for(size_t i=0;i<512;++i) s->v158_0[i]=s->v157_0[((i/1)%512)*1]+s->v148_0[((i/1)%512)*1];
/* 169: Reshape */
memcpy(s->v169_0,s->v158_0,512*sizeof(float));
/* 170: Einsum */
grouped_linear(16,32,32,s->v169_0,((const float *)(weights+1884552)),s->v170_0);
/* 178: Reshape */
memcpy(s->v178_0,s->v170_0,512*sizeof(float));
/* 179: Relu */
for(size_t i=0;i<512;++i) s->v179_0[i]=fmaxf(s->v178_0[i],0.0f);
/* 188: Transpose */
for(size_t i=0;i<512;++i) s->v188_0[i]=s->v179_0[((i/512)%1)*512+((i/512)%1)*512+((i/1)%512)*1];
/* 192: GRU */

packed_gru_step(512,512,s->v188_0,s->g192,(weights+272),(weights+639248),((const float *)(weights+1474832)),6,8,s->v192_0);

memcpy(s->g192,s->v192_0,512*sizeof(float));
memcpy(s->v192_1,s->v192_0,512*sizeof(float));

/* 193: Squeeze */
memcpy(s->v193_0,s->v192_0,512*sizeof(float));
/* 194: Transpose */
for(size_t i=0;i<512;++i) s->v194_0[i]=s->v193_0[((i/512)%1)*512+((i/512)%1)*512+((i/1)%512)*1];
/* 205: Reshape */
memcpy(s->v205_0,s->v194_0,512*sizeof(float));
/* 206: Einsum */
grouped_linear(16,32,32,s->v205_0,((const float *)(weights+1950088)),s->v206_0);
/* 214: Reshape */
memcpy(s->v214_0,s->v206_0,512*sizeof(float));
/* 215: Relu */
for(size_t i=0;i<512;++i) s->v215_0[i]=fmaxf(s->v214_0[i],0.0f);
/* 216: MatMul */

for(size_t row=0;row<1;++row)
for(size_t j=0;j<1;++j) {
    float sum=0.0f;
    for(size_t k=0;k<512;++k)
        sum += s->v215_0[row*512+k] *
               ((const float *)(weights+2106044))[k*1+j];

    s->v216_0[row*1+j]=sum;
}

/* 217: Add */
for(size_t i=0;i<1;++i) s->v217_0[i]=((const float *)(weights+2020232))[0]+s->v216_0[0];
/* 218: Sigmoid */
for(size_t i=0;i<1;++i) s->v218_0[i]=sigmoid(s->v217_0[i]);
/* 220: Mul */
for(size_t i=0;i<1;++i) s->v220_0[i]=s->v218_0[0]*((const float *)(weights+56))[0];
/* 222: Add */
for(size_t i=0;i<1;++i) s->v222_0[i]=s->v220_0[0]+((const float *)(weights+60))[0];
memcpy(out[0],s->v18_0,2048*sizeof(float));
memcpy(out[1],s->v38_0,1024*sizeof(float));
memcpy(out[2],s->v58_0,512*sizeof(float));
memcpy(out[3],s->v78_0,512*sizeof(float));
memcpy(out[4],s->v215_0,512*sizeof(float));
memcpy(out[5],s->v98_0,6144*sizeof(float));
memcpy(out[6],s->v222_0,1*sizeof(float));
}
