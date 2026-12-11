import sys
import json
import math
from pathlib import Path

root = Path(sys.argv[1])
dest = Path(sys.argv[2])

def count(shape):
    return math.prod(shape)

def strides(shape):
    return [
        count(shape[i+1:])
        for i in range(len(shape))
    ]

def index_expr(shape, target):
    assert len(shape) <= len(target)
    offset = len(target) - len(shape)
    terms = []

    for i, (dim, stride) in enumerate(
        zip(shape, strides(shape))
    ):
        j = i + offset
        assert dim in (1, target[j])

        if dim != 1:
            step = strides(target)[j]
            terms.append(
                f"((i/{step})%{dim})*{stride}"
            )

    return "+".join(terms) or "0"

header = r'''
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
'''

for name in ("enc", "erb_dec", "df_dec"):
    plan = json.loads(
        (root / f"{name}.json").read_text()
    )

    shapes = dict(plan["inputs"])
    types = {k: "float32" for k in shapes}
    refs = {}
    fields = []
    code = []
    states = []

    for i, key in enumerate(plan["inputs"]):
        refs[key] = f"in[{i}]"

    for key, entry in plan["constants"].items():
        shapes[key] = entry["shape"]
        types[key] = entry["dtype"]

        if "packed_bits" in entry:
            refs[key] = f"(weights+{entry['offset']})"
        elif entry["dtype"] in ("<f4", "=f4"):
            refs[key] = (
                f"((const float *)(weights+"
                f"{entry['offset']}))"
            )

    for node in plan["nodes"]:
        op = node["op"]
        ident = node["id"]
        ins = node["inputs"]
        outs = node["outputs"]
        attrs = node["attributes"]

        for j, key in enumerate(outs):
            shape = node["output_shapes"][j]
            dtype = node["output_types"][j]

            assert dtype == "float32", (op, dtype)

            shapes[key] = shape
            types[key] = dtype
            field = f"v{ident}_{j}"
            fields.append(
                f"float {field}[{count(shape)}];"
            )
            refs[key] = f"s->{field}"

        y = refs[outs[0]]
        shape = shapes[outs[0]]
        n = count(shape)
        x = refs[ins[0]]

        code.append(f"/* {ident}: {op} */")

        if op in ("Reshape", "Squeeze", "Unsqueeze"):
            assert count(shapes[ins[0]]) == n
            code.append(
                f"memcpy({y},{x},{n}*sizeof(float));"
            )

        elif op in ("Relu", "Sigmoid", "Tanh"):
            expr = {
                "Relu": f"fmaxf({x}[i],0.0f)",
                "Sigmoid": f"sigmoid({x}[i])",
                "Tanh": f"tanhf({x}[i])"
            }[op]

            code.append(
                f"for(size_t i=0;i<{n};++i)"
                f" {y}[i]={expr};"
            )

        elif op in ("Add", "Mul"):
            b = refs[ins[1]]
            ai = index_expr(shapes[ins[0]], shape)
            bi = index_expr(shapes[ins[1]], shape)
            symbol = "+" if op == "Add" else "*"

            code.append(
                f"for(size_t i=0;i<{n};++i)"
                f" {y}[i]={x}[{ai}]"
                f"{symbol}{b}[{bi}];"
            )

        elif op == "Transpose":
            source = shapes[ins[0]]
            perm = attrs.get(
                "perm", list(reversed(range(len(source))))
            )

            assert shape == [source[i] for i in perm]

            terms = [
                f"((i/{strides(shape)[j]})"
                f"%{shape[j]})*{strides(source)[p]}"
                for j, p in enumerate(perm)
            ]

            code.append(
                f"for(size_t i=0;i<{n};++i)"
                f" {y}[i]={x}[{'+'.join(terms)}];"
            )

        elif op == "Pad":
            batch, channels, time, width = shapes[ins[0]]
            _, _, history, _ = node["history_shape"]

            assert batch == 1 and time == 1
            assert shape == [
                1, channels, history+1, width
            ]

            field = f"h{ident}"
            fields.append(
                f"float {field}[{channels*history*width}];"
            )
            states.append(field)

            code.append(f'''
for(size_t c=0;c<{channels};++c) {{
    float *h=s->{field}+c*{history*width};
    float *p={y}+c*{(history+1)*width};

    memcpy(p,h,{history*width}*sizeof(float));
    memcpy(p+{history*width},
           {x}+c*{width},{width}*sizeof(float));

    memmove(h,p+{width},
            {history*width}*sizeof(float));
}}
''')

        elif op == "GRU":
            w, r, b = [refs[k] for k in ins[1:4]]
            wb = plan["constants"][ins[1]]["packed_bits"]
            rb = plan["constants"][ins[2]]["packed_bits"]
            hidden = shapes[ins[2]][-1]
            features = shapes[ins[0]][-1]

            assert count(shapes[ins[0]]) == features
            assert n == hidden
            assert attrs["linear_before_reset"] == 1
            assert count(shapes[outs[1]]) == hidden

            field = f"g{ident}"
            fields.append(f"float {field}[{hidden}];")
            states.append(field)

            code.append(f'''
packed_gru_step({features},{hidden},{x},s->{field},{w},{r},{b},{wb},{rb},{y});

memcpy(s->{field},{y},{hidden}*sizeof(float));
memcpy({refs[outs[1]]},{y},{hidden}*sizeof(float));
''')

        elif op == "Einsum":
            assert attrs["equation"] == "btgi,gih->btgh"

            w = refs[ins[1]]
            groups, features, hidden = shapes[ins[1]]

            assert count(shapes[ins[0]]) == groups*features
            assert n == groups*hidden

            code.append(
                f"grouped_linear({groups},{features},"
                f"{hidden},{x},{w},{y});"
            )

        elif op == "MatMul":
            w = refs[ins[1]]
            ws = shapes[ins[1]]

            assert len(ws) == 2, ws
            features, outputs = ws
            assert shapes[ins[0]][-1] == features

            rows = count(shapes[ins[0]]) // features
            assert n == rows*outputs

            code.append(f'''
for(size_t row=0;row<{rows};++row)
for(size_t j=0;j<{outputs};++j) {{
    float sum=0.0f;
    for(size_t k=0;k<{features};++k)
        sum += {x}[row*{features}+k] *
               {w}[k*{outputs}+j];

    {y}[row*{outputs}+j]=sum;
}}
''')

        elif op in ("Conv", "ConvTranspose"):
            w = refs[ins[1]]
            _, ci, hi, wi = shapes[ins[0]]
            _, co, ho, wo = shape
            kh, kw = shapes[ins[1]][-2:]

            assert shapes[ins[0]][0] == 1
            assert attrs.get("dilations",[1,1]) == [1,1]

            sy, sx = attrs["strides"]
            py, px, _, _ = attrs["pads"]
            group = attrs.get("group",1)
            trans = int(op == "ConvTranspose")

            if len(ins) > 2 and ins[2]:
                b = refs[ins[2]]
            else:
                b = f"zero{ident}"
                code.append(
                    f"const float {b}[{co}]={{0}};"
                )

            dims = [
                ci,hi,wi,co,kh,kw,group,
                sy,sx,py,px,ho,wo,trans
            ]

            code.append(
                f"const int32_t d{ident}[14]="
                "{"+",".join(map(str,dims))+"};"
            )

            code.append(
                f"conv({x},{w},{b},{y},d{ident});"
            )

        else:
            raise RuntimeError(f"Unsupported operator: {op}")

    for i, key in enumerate(plan["outputs"]):
        code.append(
            f"memcpy(out[{i}],{refs[key]},"
            f"{count(shapes[key])}*sizeof(float));"
        )

    source = header + "\ntypedef struct {\n"
    source += "\n".join(fields)
    source += f"\n}} {name}_state;\n"

    source += f'''
size_t {name}_size(void) {{
    return sizeof({name}_state);
}}

void {name}_reset(void *state) {{
    memset(state,0,sizeof({name}_state));
}}

void {name}_run(void *state,
                const unsigned char *weights,
                const float *const *in,
                float *const *out) {{
    {name}_state *s=state;
'''
    source += "\n".join(code) + "\n}\n"

    (dest / f"{name}.c").write_text(source)

    print(name, "compiled operations:", len(plan["nodes"]))

print("NATIVE SOURCE GENERATION: PASS")
