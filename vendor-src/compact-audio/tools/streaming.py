import sys
import tarfile
import numpy as np
import onnx
from onnx import numpy_helper, helper
from onnx.reference import ReferenceEvaluator

ATOL = 5e-5
RTOL = 2e-4

class Streaming:
    def __init__(self, model):
        self.model = model
        self.graph = model.graph
        self.evaluator = ReferenceEvaluator(model)
        self.constants = {
            t.name: numpy_helper.to_array(t)
            for t in self.graph.initializer
        }
        self.reset()

    def reset(self):
        self.history = {}
        self.states = {}

    def run(self, inputs):
        values = dict(self.constants)
        values.update(inputs)

        for i, (node, op) in enumerate(zip(
            self.graph.node,
            self.evaluator.rt_nodes_
        )):
            args = [
                values[k] if k else None
                for k in node.input
            ]

            if node.op_type == "Pad":
                x = args[0]
                pads = np.asarray(args[1])
                n = int(pads[2])

                assert x.ndim == 4
                assert n > 0
                expected = np.zeros(8, dtype=pads.dtype)
                expected[2] = n
                assert np.array_equal(pads, expected)

                attrs = {
                    a.name: helper.get_attribute_value(a)
                    for a in node.attribute
                }

                assert attrs.get(
                    "mode", b"constant"
                ) == b"constant"

                if len(args) > 2 and args[2] is not None:
                    assert np.all(args[2] == 0)

                if i not in self.history:
                    shape = list(x.shape)
                    shape[2] = n
                    self.history[i] = np.zeros(
                        shape, dtype=x.dtype
                    )

                padded = np.concatenate(
                    [self.history[i], x], axis=2
                )

                self.history[i] = padded[
                    :, :, -n:, :
                ].copy()

                out = (padded,)

            elif node.op_type == "GRU":
                assert len(args) >= 6
                assert len(node.output) == 2

                if i in self.states:
                    args[5] = self.states[i]
                else:
                    assert np.all(args[5] == 0)

                out = op.run(*args)
                self.states[i] = out[1].copy()

            else:
                out = op.run(*args)

            values.update(zip(node.output, out))

        return {
            v.name: values[v.name]
            for v in self.graph.output
        }

def make_inputs(model, frames, seed):
    rng = np.random.default_rng(seed)
    inputs, axes = {}, {}

    for v in model.graph.input:
        dims = []
        for i, d in enumerate(
            v.type.tensor_type.shape.dim
        ):
            if d.dim_param == "S":
                dims.append(frames)
                axes[v.name] = i
            elif d.HasField("dim_value"):
                dims.append(d.dim_value)
            else:
                raise RuntimeError(
                    f"Unknown dimension: {v.name}"
                )

        inputs[v.name] = rng.normal(
            0, 0.3, dims
        ).astype(np.float32)

    return inputs, axes

def slice_inputs(inputs, axes, start, end):
    result = {}
    for name, x in inputs.items():
        if name not in axes:
            result[name] = x
            continue

        index = [slice(None)] * x.ndim
        index[axes[name]] = slice(start, end)
        result[name] = x[tuple(index)]

    return result

def output_axes(model, expected, frames):
    axes = {}

    for v in model.graph.output:
        dims = v.type.tensor_type.shape.dim
        symbolic = [
            i for i, d in enumerate(dims)
            if d.dim_param == "S"
        ]

        if len(symbolic) == 1:
            axes[v.name] = symbolic[0]
        else:
            candidates = [
                i for i, n in enumerate(
                    expected[v.name].shape
                ) if n == frames
            ]
            assert len(candidates) == 1, (
                v.name, expected[v.name].shape
            )
            axes[v.name] = candidates[0]

    return axes

def verify(label, actual, expected):
    for name, ref in expected.items():
        got = actual[name]

        assert got.shape == ref.shape, (
            name, got.shape, ref.shape
        )
        assert np.isfinite(got).all()
        assert np.isfinite(ref).all()

        error = float(np.max(np.abs(got-ref)))

        np.testing.assert_allclose(
            got, ref, atol=ATOL, rtol=RTOL,
            err_msg=f"{label}: {name}"
        )

        print(label, name,
              f"max_abs_error={error:.9g}")

def collect(parts, axes):
    return {
        name: np.concatenate(
            [p[name] for p in parts],
            axis=axis
        )
        for name, axis in axes.items()
    }

def execute(stream, inputs, ia, oa, chunks):
    parts = []
    pos = 0

    for n in chunks:
        parts.append(stream.run(
            slice_inputs(inputs, ia, pos, pos+n)
        ))
        pos += n

    return collect(parts, oa)

def test(model):
    frames = 37
    a, ia = make_inputs(model, frames, 43)
    b, _ = make_inputs(model, frames, 97)

    ref = ReferenceEvaluator(model)
    names = [v.name for v in model.graph.output]

    expected_a = dict(zip(names, ref.run(None, a)))
    expected_b = dict(zip(names, ref.run(None, b)))

    oa = output_axes(model, expected_a, frames)

    stream = Streaming(model)

    verify(
        "single-hop",
        execute(stream, a, ia, oa, [1]*frames),
        expected_a
    )

    stream.reset()

    verify(
        "irregular-chunks",
        execute(stream, a, ia, oa,
                [3, 1, 7, 2, 11, 13]),
        expected_a
    )

    stream.reset()
    other = Streaming(model)
    pa, pb = [], []

    for i in range(frames):
        pa.append(stream.run(
            slice_inputs(a, ia, i, i+1)
        ))
        pb.append(other.run(
            slice_inputs(b, ia, i, i+1)
        ))

    verify("isolated-A", collect(pa, oa), expected_a)
    verify("isolated-B", collect(pb, oa), expected_b)

    stream.reset()

    verify(
        "reset",
        execute(stream, a, ia, oa, [frames]),
        expected_a
    )

    print("GRAPH STREAMING EQUIVALENCE: PASS")

with tarfile.open(sys.argv[1]) as archive:
    count = 0

    for member in archive:
        if not member.name.endswith(".onnx"):
            continue

        print("\n===", member.name, "===", flush=True)

        model = onnx.load_model_from_string(
            archive.extractfile(member).read()
        )

        test(model)
        count += 1

    assert count == 3

print("\nALL STREAMING GRAPH TESTS: PASS")
