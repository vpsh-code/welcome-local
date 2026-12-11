#!/usr/bin/env python3
"""Regenerate THIRD_PARTY_NOTICES.md: fixed component text plus the Rust crate list from Cargo metadata."""
import json, pathlib, subprocess

root = pathlib.Path(__file__).resolve().parents[1]
meta = json.loads(subprocess.check_output(["cargo", "metadata", "--offline", "--format-version", "1"], cwd=root))
crates = sorted({(p["name"], p["version"], p.get("license") or "see crate", p.get("repository") or "https://crates.io/crates/" + p["name"])
                 for p in meta["packages"] if p["source"]})
head = (root / "docs" / "THIRD_PARTY_HEAD.md").read_text()
rows = "\n".join(f"| {n} | {v} | {l} | {r} |" for n, v, l, r in crates)
(root / "THIRD_PARTY_NOTICES.md").write_text(
    head + "\n## Rust crates compiled into the controller\n\n"
    "Each crate is distributed under the licence shown (where two are shown with OR, the user may choose). "
    "The full text and copyright lines are in each crate's published source at the address shown.\n\n"
    "| Crate | Version | Licence | Source |\n|---|---|---|---|\n" + rows + "\n")
print(len(crates), "crates")
