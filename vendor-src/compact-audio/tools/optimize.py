import sys
import csv
import json
import io
import tarfile
import tempfile
import subprocess
import hashlib
from pathlib import Path

import numpy as np
import onnx
from onnx import numpy_helper

root = Path(sys.argv[1])
work = root / "weight-optimization"
source = root / "weight-sensitivity/sensitivity.py"

# Reuse validated model discovery, quantization
# and audio quality measurement functions.
text = source.read_text()

marker = 'results = work / "results.csv"'
assert text.count(marker) == 1

prefix = text.split(marker)[0]

# Do not modify the completed experiment identity.
start = prefix.index("identity_path =")
end = prefix.index("def read_pcm", start)
prefix = prefix[:start] + prefix[end:]

namespace = {
    "__file__": str(source),
    "__name__": "optimization"
}

exec(compile(prefix, str(source), "exec"), namespace)

targets = namespace["targets"]
models = namespace["models"]
members = namespace["members"]
quantize = namespace["quantize"]
weight_tensors = namespace["weight_tensors"]
metrics = namespace["metrics"]
read_pcm = namespace["read_pcm"]
baseline = namespace["baseline"]
pcm = namespace["pcm"]
audio = namespace["audio"]
BASE = namespace["BASE_SIZE"]

import os

env = os.environ.copy()
env.pop("PACE", None)
env.pop("DF_MODEL_ARCHIVE", None)
env["OPENBLAS_NUM_THREADS"] = "1"
env["OMP_NUM_THREADS"] = "1"

keys = [
    (Path(member).stem, node, role)
    for member, node, role, tensor in targets
]

assert len(keys) == 12

with (root / "weight-sensitivity/results.csv").open() as f:
    rows = list(csv.DictReader(f))

assert len(rows) == 48

initial = [32] * len(keys)

for i, key in enumerate(keys):
    passing = [
        row for row in rows
        if (
            row["graph"],
            int(row["node"]),
            row["matrix"]
        ) == key and row["pass"] == "1"
    ]

    if passing:
        initial[i] = int(min(
            passing,
            key=lambda row: int(row["bits"])
        )["bits"])

def model_size(bits):
    total = BASE

    for b in bits:
        n = 1536 * 512

        if b == 32:
            continue
        elif b == 16:
            size = n * 2
        else:
            size = n * b // 8 + n // 64 * 4

        total -= n * 4 - size

    return total

identity = {
    "script": hashlib.sha256(
        Path(__file__).read_bytes()
    ).hexdigest(),
    "source": hashlib.sha256(
        source.read_bytes()
    ).hexdigest(),
    "inputs": namespace["identity"],
    "sensitivity_results": hashlib.sha256(
        (root / "weight-sensitivity/results.csv").read_bytes()
    ).hexdigest()
}

identity_file = work / "identity.json"

if identity_file.exists():
    assert json.loads(
        identity_file.read_text()
    ) == identity, "Experiment identity changed"
else:
    identity_file.write_text(
        json.dumps(identity, indent=2) + "\n"
    )

cache_file = work / "evaluations.jsonl"
cache = {}

if cache_file.exists():
    for line in cache_file.read_text().splitlines():
        result = json.loads(line)
        cache[tuple(result["bits"])] = result

MAX_NEW_TESTS = 60
new_tests = 0

def evaluate(bits):
    global new_tests

    bits = tuple(bits)

    if bits in cache:
        return cache[bits]

    if new_tests >= MAX_NEW_TESTS:
        return None

    new_tests += 1

    graphs = {
        name: onnx.load_model_from_string(data)
        for name, data in models.items()
    }

    for target, precision in zip(targets, bits):
        if precision == 32:
            continue

        member, node, role, key = target
        tensor = weight_tensors(graphs[member])[key]

        original = numpy_helper.to_array(tensor)
        restored, _ = quantize(original, precision)

        tensor.CopyFrom(
            numpy_helper.from_array(
                restored, name=tensor.name
            )
        )

        np.testing.assert_array_equal(
            numpy_helper.to_array(tensor),
            restored
        )

    modified = {}

    for name, model in graphs.items():
        onnx.checker.check_model(model)
        modified[name] = model.SerializeToString()

    with tempfile.TemporaryDirectory(
        prefix="candidate-", dir=work
    ) as directory:
        tmp = Path(directory)
        candidate = tmp / "model.tar.gz"
        output = tmp / "output.pcm"
        timing = tmp / "timing.tsv"

        with tarfile.open(candidate, "w:gz") as archive:
            for member, data in members:
                info = tarfile.TarInfo(member.name)
                info.mode = member.mode
                info.type = member.type

                if member.isdir():
                    archive.addfile(info)
                    continue

                payload = modified.get(member.name, data)
                info.size = len(payload)
                archive.addfile(
                    info, io.BytesIO(payload)
                )

        run = subprocess.run(
            [
                str(pcm), str(candidate), "2",
                str(audio), str(output), str(timing)
            ],
            env=env,
            capture_output=True,
            text=True,
            timeout=300
        )

        if run.returncode != 0:
            (work / "failure.log").write_text(
                run.stderr[-12000:]
            )
            raise RuntimeError("Audio worker failed")

        assert timing.stat().st_size > 0
        measured = metrics(read_pcm(output))

    sd = [
        m["sisdr"] - b["sisdr"]
        for m, b in zip(measured, baseline)
    ]

    st = [
        m["stoi"] - b["stoi"]
        for m, b in zip(measured, baseline)
    ]

    passed = bool(
        np.median(sd) >= 0
        and min(sd) >= -0.10
        and np.median(st) >= 0
        and min(st) >= -0.001
        and all(
            m["lag"] <= b["lag"]
            and m["clips"] <= b["clips"]
            for m, b in zip(measured, baseline)
        )
    )

    result = {
        "bits": list(bits),
        "bytes": model_size(bits),
        "sisdr_delta": sd,
        "stoi_delta": st,
        "metrics": measured,
        "pass": passed
    }

    with cache_file.open("a") as f:
        f.write(json.dumps(
            result, allow_nan=False
        ) + "\n")
        f.flush()
        os.fsync(f.fileno())

    cache[bits] = result

    print(
        f"Test {len(cache):3} | "
        f"{result['bytes']/1e6:6.2f} MB | "
        f"SI-SDR {sd[0]:+.5f}/{sd[1]:+.5f} | "
        f"STOI {st[0]:+.6f}/{st[1]:+.6f} | "
        f"{'PASS' if passed else 'FAIL'}",
        flush=True
    )

    return result

def violation(result):
    sd = result["sisdr_delta"]
    st = result["stoi_delta"]

    score = (
        max(0, -float(np.median(sd))) / 0.10
        + max(0, -0.10-min(sd)) / 0.10
        + max(0, -float(np.median(st))) / 0.001
        + max(0, -0.001-min(st)) / 0.001
    )

    for m, b in zip(result["metrics"], baseline):
        if m["lag"] > b["lag"]:
            score += 100
        if m["clips"] > b["clips"]:
            score += 100

    return score

print("\n=== FP32 CONTROL ===", flush=True)

control = evaluate([32] * 12)
assert control is not None
assert control["pass"]
assert max(map(abs, control["sisdr_delta"])) < 1e-8
assert max(map(abs, control["stoi_delta"])) < 1e-8

print("\n=== COMBINED INITIAL CANDIDATE ===", flush=True)

current = evaluate(initial)
assert current is not None

levels = [4, 6, 8, 16, 32]

print("\n=== RESTORE PRECISION IF NECESSARY ===", flush=True)

while not current["pass"] and new_tests < MAX_NEW_TESTS:
    alternatives = []

    for i, b in enumerate(current["bits"]):
        if b == 32:
            continue

        trial = current["bits"].copy()
        trial[i] = levels[levels.index(b)+1]

        result = evaluate(trial)

        if result is None:
            break

        alternatives.append(result)

    if not alternatives:
        break

    current = min(
        alternatives,
        key=lambda r: (
            not r["pass"],
            violation(r),
            r["bytes"]
        )
    )

print("\n=== SEARCH FOR FURTHER SAVINGS ===", flush=True)

while new_tests < MAX_NEW_TESTS:
    passing = [
        result for result in cache.values()
        if result["pass"]
    ]

    best = min(passing, key=lambda r: r["bytes"])
    improved = False

    for i, b in enumerate(best["bits"]):
        for lower in levels:
            if lower >= b:
                continue

            trial = best["bits"].copy()
            trial[i] = lower

            result = evaluate(trial)

            if result is None:
                break

            if (
                result["pass"]
                and result["bytes"] < best["bytes"]
            ):
                improved = True
                break

        if improved or new_tests >= MAX_NEW_TESTS:
            break

    if not improved:
        break

passing = [
    result for result in cache.values()
    if result["pass"]
]

best = min(passing, key=lambda r: r["bytes"])

summary = {
    "original_bytes": BASE,
    "initial_combined": cache[tuple(initial)],
    "best": best,
    "total_evaluations": len(cache),
    "matrix_precision": [
        {
            "graph": key[0],
            "node": key[1],
            "matrix": key[2],
            "bits": bits
        }
        for key, bits in zip(keys, best["bits"])
    ]
}

(work / "best.json").write_text(
    json.dumps(summary, indent=2) + "\n"
)

print("\n=== BEST PASSING CONFIGURATION ===")

for key, bits in zip(keys, best["bits"]):
    print(*key, bits, "bits")

print("Original bytes:", BASE)
print("Projected compact bytes:", best["bytes"])
print("Savings:", round(
    100 * (1-best["bytes"]/BASE), 2
), "%")

print("SI-SDR delta:", best["sisdr_delta"])
print("STOI delta:", best["stoi_delta"])
print("Total evaluations:", len(cache))
print("New evaluations:", new_tests)
print("OPTIMIZATION ROUND COMPLETE")
