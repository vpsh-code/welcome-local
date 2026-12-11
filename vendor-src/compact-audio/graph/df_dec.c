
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
float v11_0[512];
float v12_0[512];
float v20_0[512];
float v21_0[512];
float v30_0[512];
float v35_0[512];
float v35_1[512];
float g35[512];
float v36_0[512];
float v41_0[512];
float v41_1[512];
float g41[512];
float v42_0[512];
float v47_0[512];
float v47_1[512];
float g47[512];
float v48_0[512];
float v49_0[512];
float v55_0[512];
float v56_0[512];
float v64_0[512];
float v65_0[512];
float v82_0[30720];
float h82[24576];
float v83_0[960];
float v84_0[960];
float v85_0[960];
float v86_0[960];
float v87_0[1];
float v88_0[1];
float v89_0[1];
float v101_0[512];
float v102_0[960];
float v110_0[960];
float v111_0[960];
float v117_0[960];
float v118_0[960];
} df_dec_state;

size_t df_dec_size(void) {
    return sizeof(df_dec_state);
}

void df_dec_reset(void *state) {
    memset(state,0,sizeof(df_dec_state));
}

void df_dec_run(void *state,
                const unsigned char *weights,
                const float *const *in,
                float *const *out) {
    df_dec_state *s=state;
/* 11: Reshape */
memcpy(s->v11_0,in[0],512*sizeof(float));
/* 12: Einsum */
grouped_linear(8,64,64,s->v11_0,((const float *)(weights+6760)),s->v12_0);
/* 20: Reshape */
memcpy(s->v20_0,s->v12_0,512*sizeof(float));
/* 21: Relu */
for(size_t i=0;i<512;++i) s->v21_0[i]=fmaxf(s->v20_0[i],0.0f);
/* 30: Transpose */
for(size_t i=0;i<512;++i) s->v30_0[i]=s->v21_0[((i/512)%1)*512+((i/512)%1)*512+((i/1)%512)*1];
/* 35: GRU */

packed_gru_step(512,512,s->v30_0,s->g35,(weights+326688),(weights+769056),((const float *)(weights+1211424)),4,4,s->v35_0);

memcpy(s->g35,s->v35_0,512*sizeof(float));
memcpy(s->v35_1,s->v35_0,512*sizeof(float));

/* 36: Squeeze */
memcpy(s->v36_0,s->v35_0,512*sizeof(float));
/* 41: GRU */

packed_gru_step(512,512,s->v36_0,s->g41,(weights+1223712),(weights+1666080),((const float *)(weights+2108448)),4,4,s->v41_0);

memcpy(s->g41,s->v41_0,512*sizeof(float));
memcpy(s->v41_1,s->v41_0,512*sizeof(float));

/* 42: Squeeze */
memcpy(s->v42_0,s->v41_0,512*sizeof(float));
/* 47: GRU */

packed_gru_step(512,512,s->v42_0,s->g47,(weights+2120736),(weights+2759712),((const float *)(weights+4332576)),6,16,s->v47_0);

memcpy(s->g47,s->v47_0,512*sizeof(float));
memcpy(s->v47_1,s->v47_0,512*sizeof(float));

/* 48: Squeeze */
memcpy(s->v48_0,s->v47_0,512*sizeof(float));
/* 49: Transpose */
for(size_t i=0;i<512;++i) s->v49_0[i]=s->v48_0[((i/512)%1)*512+((i/512)%1)*512+((i/1)%512)*1];
/* 55: Reshape */
memcpy(s->v55_0,in[0],512*sizeof(float));
/* 56: Einsum */
grouped_linear(16,32,32,s->v55_0,((const float *)(weights+260712)),s->v56_0);
/* 64: Reshape */
memcpy(s->v64_0,s->v56_0,512*sizeof(float));
/* 65: Add */
for(size_t i=0;i<512;++i) s->v65_0[i]=s->v49_0[((i/1)%512)*1]+s->v64_0[((i/1)%512)*1];
/* 82: Pad */

for(size_t c=0;c<64;++c) {
    float *h=s->h82+c*384;
    float *p=s->v82_0+c*480;

    memcpy(p,h,384*sizeof(float));
    memcpy(p+384,
           in[1]+c*96,96*sizeof(float));

    memmove(h,p+96,
            384*sizeof(float));
}

/* 83: Conv */
const float zero83[10]={0};
const int32_t d83[14]={64,5,96,10,5,1,2,1,1,0,0,1,96,0};
conv(s->v82_0,((const float *)(weights+356)),zero83,s->v83_0,d83);
/* 84: Conv */
const int32_t d84[14]={10,1,96,10,1,1,1,1,1,0,0,1,96,0};
conv(s->v83_0,((const float *)(weights+326248)),((const float *)(weights+326648)),s->v84_0,d84);
/* 85: Relu */
for(size_t i=0;i<960;++i) s->v85_0[i]=fmaxf(s->v84_0[i],0.0f);
/* 86: Transpose */
for(size_t i=0;i<960;++i) s->v86_0[i]=s->v85_0[((i/960)%1)*960+((i/960)%1)*96+((i/10)%96)*1+((i/1)%10)*96];
/* 87: MatMul */

for(size_t row=0;row<1;++row)
for(size_t j=0;j<1;++j) {
    float sum=0.0f;
    for(size_t k=0;k<512;++k)
        sum += s->v65_0[row*512+k] *
               ((const float *)(weights+4344864))[k*1+j];

    s->v87_0[row*1+j]=sum;
}

/* 88: Add */
for(size_t i=0;i<1;++i) s->v88_0[i]=((const float *)(weights+6756))[0]+s->v87_0[0];
/* 89: Sigmoid */
for(size_t i=0;i<1;++i) s->v89_0[i]=sigmoid(s->v88_0[i]);
/* 101: Reshape */
memcpy(s->v101_0,s->v65_0,512*sizeof(float));
/* 102: Einsum */
grouped_linear(16,32,60,s->v101_0,((const float *)(weights+137832)),s->v102_0);
/* 110: Reshape */
memcpy(s->v110_0,s->v102_0,960*sizeof(float));
/* 111: Tanh */
for(size_t i=0;i<960;++i) s->v111_0[i]=tanhf(s->v110_0[i]);
/* 117: Reshape */
memcpy(s->v117_0,s->v111_0,960*sizeof(float));
/* 118: Add */
for(size_t i=0;i<960;++i) s->v118_0[i]=s->v117_0[((i/10)%96)*10+((i/1)%10)*1]+s->v86_0[((i/10)%96)*10+((i/1)%10)*1];
memcpy(out[0],s->v118_0,960*sizeof(float));
memcpy(out[1],s->v89_0,1*sizeof(float));
}
