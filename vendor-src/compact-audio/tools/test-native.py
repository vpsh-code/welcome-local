import sys
import json
import ctypes as c
import tarfile
import time
from pathlib import Path

import numpy as np
import onnx

root = Path(sys.argv[1])
names = ("enc", "erb_dec", "df_dec")

source = (root / "streaming.py").read_text()
marker = "with tarfile.open(sys.argv[1]) as archive:"
assert source.count(marker) == 1

namespace = {}
exec(source.split(marker)[0], namespace)
Streaming = namespace["Streaming"]

lib = c.CDLL(str(root / "compiled/inference.so"))
FloatPtr = c.POINTER(c.c_float)
PtrArray = c.POINTER(FloatPtr)

def pointer(array):
    return array.ctypes.data_as(FloatPtr)

class Native:
    def __init__(self, name):
        self.plan = json.loads(
            (root / "specialized" / f"{name}.json").read_text()
        )

        blob = (
            root / "specialized" / f"{name}.bin"
        ).read_bytes()

        # Aligned storage for native parameter access.
        self.weights = np.frombuffer(
            blob, dtype=np.uint8
        ).copy()

        assert self.weights.ctypes.data % 4 == 0
        assert sys.byteorder == "little"

        size = getattr(lib, name + "_size")
        size.argtypes = []
        size.restype = c.c_size_t

        self.state = c.create_string_buffer(size())

        self.reset_fn = getattr(lib, name + "_reset")
        self.reset_fn.argtypes = [c.c_void_p]
        self.reset_fn.restype = None

        self.run_fn = getattr(lib, name + "_run")
        self.run_fn.argtypes = [
            c.c_void_p, c.c_void_p,
            PtrArray, PtrArray
        ]
        self.run_fn.restype = None

        shapes = dict(self.plan["inputs"])

        for node in self.plan["nodes"]:
            shapes.update(zip(
                node["outputs"],
                node["output_shapes"]
            ))

        self.outputs = {
            k: np.empty(shapes[k], np.float32)
            for k in self.plan["outputs"]
        }

        self.output_ptrs = (
            FloatPtr * len(self.outputs)
        )(*[pointer(x) for x in self.outputs.values()])

        print(name, "allocated state/workspace bytes:", size())
        self.reset()

    def reset(self):
        self.reset_fn(self.state)

    def run(self, inputs):
        arrays = []

        for key, shape in self.plan["inputs"].items():
            x = np.ascontiguousarray(
                inputs[key], dtype=np.float32
            )
            assert list(x.shape) == shape
            arrays.append(x)

        ptrs = (FloatPtr * len(arrays))(
            *[pointer(x) for x in arrays]
        )

        self.run_fn(
            self.state,
            self.weights.ctypes.data,
            ptrs,
            self.output_ptrs
        )

        return self.outputs

models = {}

with tarfile.open(sys.argv[2]) as archive:
    for member in archive:
        if member.name.endswith(".onnx"):
            models[Path(member.name).stem] = (
                onnx.load_model_from_string(
                    archive.extractfile(member).read()
                )
            )

assert set(models) == set(names)

reference = {
    name: Streaming(models[name])
    for name in names
}

native = {
    name: Native(name)
    for name in names
}

def pipeline(engine, features):
    enc = engine["enc"].run(features)

    erb = engine["erb_dec"].run({
        k: enc[k]
        for k in ("emb", "e3", "e2", "e1", "e0")
    })

    df = engine["df_dec"].run({
        k: enc[k]
        for k in ("emb", "c0")
    })

    return {"enc": enc, "erb_dec": erb, "df_dec": df}

rng = np.random.default_rng(43)

def features():
    return {
        "feat_erb": rng.normal(
            0, 0.3, (1,1,1,32)
        ).astype(np.float32),

        "feat_spec": rng.normal(
            0, 0.3, (1,2,1,96)
        ).astype(np.float32)
    }

errors = {}
timings = []

def verify(expected, actual, hop):
    for name in names:
        for key, ref in expected[name].items():
            got = actual[name][key]

            assert np.isfinite(ref).all()
            assert np.isfinite(got).all()

            np.testing.assert_allclose(
                got, ref,
                atol=5e-5, rtol=2e-4,
                err_msg=f"{name}/{key}, hop {hop}"
            )

            label = f"{name}/{key}"
            errors[label] = max(
                errors.get(label, 0),
                float(np.max(np.abs(got-ref)))
            )

for hop in range(256):
    frame = features()
    expected = pipeline(reference, frame)

    start = time.perf_counter_ns()
    actual = pipeline(native, frame)
    timings.append(
        (time.perf_counter_ns()-start)/1e6
    )

    verify(expected, actual, hop)

for key, error in errors.items():
    print(key, f"max_abs_error={error:.9g}")

print("256 CHAINED NATIVE HOPS: PASS")

for engine in (reference, native):
    for graph in engine.values():
        graph.reset()

frame = features()
verify(
    pipeline(reference, frame),
    pipeline(native, frame),
    "reset"
)

print("NATIVE RESET: PASS")

print("Mono graph timing ms median/p95/p99/max:",
      *np.percentile(timings, [50,95,99,100]))

print("COMPILED NATIVE INFERENCE: PASS")
