import ctypes as C
import json
import sys
import tarfile
import time
import hashlib
from pathlib import Path

import numpy as np
import onnx
from onnx import numpy_helper

root = Path(sys.argv[1])
dest = root / "packed-native"

config = json.loads(
    (root / "weight-optimization/best.json").read_text()
)

precisions = {
    (m["graph"], m["node"], m["matrix"]): m["bits"]
    for m in config["matrix_precision"]
}

native = C.CDLL(str(dest / "packed.so"))
reference = C.CDLL(str(root / "integrated/gru-vector.so"))

ptr = C.c_void_p
sz = C.c_size_t

native.packed_gru_step.argtypes = [
    sz, sz, ptr, ptr, ptr, ptr, ptr,
    C.c_uint, C.c_uint, ptr
]
native.packed_gru_step.restype = None

reference.gru_step.argtypes = [
    sz, sz, ptr, ptr, ptr, ptr, ptr, ptr
]
reference.gru_step.restype = None

def address(a):
    return C.c_void_p(a.ctypes.data)

def pack(a, bits):
    a = np.ascontiguousarray(a, dtype=np.float32)

    if bits == 16:
        h = a.astype("<f2")
        return h.tobytes(), h.astype(np.float32)

    blocks = a.reshape(-1, 64)
    limit = (1 << (bits - 1)) - 1

    scales = np.max(
        np.abs(blocks), axis=1, keepdims=True
    ) / limit

    scales = np.where(
        scales == 0, 1.0, scales
    ).astype("<f4")

    q = np.clip(
        np.rint(blocks / scales), -limit, limit
    ).astype(np.int32)

    u = q & ((1 << bits) - 1)

    shifts = np.arange(bits, dtype=np.int32)
    binary = ((u[..., None] >> shifts) & 1)

    payload = np.packbits(
        binary.reshape(-1, 64 * bits),
        axis=1, bitorder="little"
    )

    packed = np.concatenate([
        payload,
        scales.view(np.uint8).reshape(-1, 4)
    ], axis=1)

    restored = (q * scales).astype(
        np.float32
    ).reshape(a.shape)

    return packed.tobytes(), restored

def tensors(model):
    result = {
        t.name: numpy_helper.to_array(t)
        for t in model.graph.initializer
    }

    for node in model.graph.node:
        if node.op_type == "Constant":
            for attr in node.attribute:
                if attr.name == "value":
                    result[node.output[0]] = (
                        numpy_helper.to_array(attr.t)
                    )

    return result

original = root / "parallel/artifacts/original-ll.tar.gz"
selected = root / "live-preview/8472408.tar.gz"

rng = np.random.default_rng(42)
total = 0
results = []
seen = set()

with tarfile.open(original) as src, \
     tarfile.open(selected) as candidate:

    for member in src.getmembers():
        if not member.name.endswith(".onnx"):
            continue

        graph = Path(member.name).stem

        model = onnx.load_model_from_string(
            src.extractfile(member).read()
        )

        selected_model = onnx.load_model_from_string(
            candidate.extractfile(member.name).read()
        )

        ts = tensors(model)
        cs = tensors(selected_model)

        for idx, node in enumerate(model.graph.node):
            if node.op_type != "GRU":
                continue

            matrices = []
            bits_used = []

            for role, key in zip(
                ("W", "R"), node.input[1:3]
            ):
                identity = (graph, idx, role)
                bits = precisions[identity]
                seen.add(identity)

                packed, restored = pack(ts[key], bits)

                assert np.array_equal(
                    restored, cs[key]
                ), (identity, "weight mismatch")

                path = dest / f"{graph}-{idx}-{role}.bin"
                path.write_bytes(packed)

                total += len(packed)

                matrices.append((
                    np.frombuffer(packed, dtype=np.uint8),
                    restored
                ))
                bits_used.append(bits)

            (pw, w), (pr, r) = matrices

            bias = np.ascontiguousarray(
                ts[node.input[3]], dtype=np.float32
            )

            hidden = r.shape[-1]
            inputs = w.shape[-1]

            x = rng.normal(
                0, 0.1, inputs
            ).astype(np.float32)

            prev = rng.normal(
                0, 0.1, hidden
            ).astype(np.float32)

            expected = np.empty(hidden, np.float32)
            actual = np.empty_like(expected)

            def run_ref():
                reference.gru_step(
                    inputs, hidden,
                    address(x), address(prev),
                    address(w), address(r),
                    address(bias), address(expected)
                )

            def run_packed():
                native.packed_gru_step(
                    inputs, hidden,
                    address(x), address(prev),
                    address(pw), address(pr),
                    address(bias), *bits_used,
                    address(actual)
                )

            error = 0.0
            ref_times = []
            packed_times = []

            for i in range(64):
                x[:] = rng.normal(0, 0.1, inputs)

                t = time.perf_counter_ns()
                run_ref()
                ref_times.append(time.perf_counter_ns()-t)

                t = time.perf_counter_ns()
                run_packed()
                packed_times.append(time.perf_counter_ns()-t)

                assert np.allclose(
                    actual, expected,
                    atol=2e-5, rtol=2e-4
                ), (graph, idx, "GRU mismatch")

                error = max(
                    error,
                    float(np.max(np.abs(actual-expected)))
                )

                prev[:] = expected

            ref_ms = np.median(ref_times) / 1e6
            packed_ms = np.median(packed_times) / 1e6

            result = {
                "graph": graph,
                "node": idx,
                "bits": bits_used,
                "max_error": error,
                "reference_ms": float(ref_ms),
                "packed_ms": float(packed_ms)
            }

            results.append(result)
            print(json.dumps(result), flush=True)

assert seen == set(precisions)
assert len(results) == 6

other = 38995800 - 37748736
assert total + other == 8472408

print("Packed GRU bytes:", total)
print("Other parameter bytes:", other)
print("Total model parameter bytes:", total + other)

print("Reference GRU median sum (ms):",
      sum(r["reference_ms"] for r in results))

print("Packed GRU median sum (ms):",
      sum(r["packed_ms"] for r in results))

(dest / "verification.json").write_text(
    json.dumps(results, indent=2)
)

with (dest / "weights.sha256").open("w") as f:
    for path in sorted(dest.glob("*.bin")):
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        f.write(f"{digest}  {path.name}\n")

print("PACKED WEIGHT AND GRU VERIFICATION: PASS")
