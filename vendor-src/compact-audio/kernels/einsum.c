#include <stddef.h>
/* One time step of btgi,gih->btgh, with weights shared across frames. */
void grouped_linear(size_t groups, size_t inputs, size_t outputs,
                    const float *x, const float *weights, float *y) {
    for (size_t g=0; g<groups; ++g) {
        float *dst=y+g*outputs;
        for (size_t j=0;j<outputs;++j) dst[j]=0;
        for (size_t i=0;i<inputs;++i) {
            const float scalar=x[g*inputs+i];
            const float *row=weights+(g*inputs+i)*outputs;
            for (size_t j=0;j<outputs;++j) dst[j]+=scalar*row[j];
        }
    }
}
