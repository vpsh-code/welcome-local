#!/usr/bin/env bash
# Scan only explicitly allowed source files; never print secrets or inspect camera data.
set -euo pipefail
umask 077
cd "$(dirname -- "$0")/.."
command -v gitleaks >/dev/null || { echo 'Gitleaks is required.' >&2; exit 1; }
mkdir -p .build
scan=$(mktemp -d .build/source-scan.XXXXXXXX)
trap 'rm -rf -- "$scan"' EXIT
# Every file below is intended for source control; runtime and binary files are excluded.
files=(Cargo.toml Cargo.lock README.md LICENSE THIRD_PARTY_NOTICES.md SECURITY.md CHANGELOG.md versions.lock Dockerfile compose.yaml .gitignore .dockerignore src/main.rs src/gui.rs src/native_gui.rs src/ui/index.html src/ui/style.css src/ui/app.js desktop/Cargo.toml desktop/build.rs desktop/tauri.conf.json desktop/src/main.rs desktop/icons/icon.png scripts/open-setup.sh scripts/launch-native.sh scripts/camera-led.go docs/GRAPHICAL-SETUP.md config/initial.yaml config/apple-initial.yaml config/netatmo-welcome-local.service config/netatmo-welcome-apple.service docs/RELEASE.md scripts/build-private.sh scripts/verify-vendor.sh scripts/install-native.sh scripts/uninstall-native.sh scripts/entrypoint.sh scripts/scan-source.sh .github/workflows/ci.yml .github/workflows/private-ghcr.yml)
[[ ! -f base-images.lock ]] || files+=(base-images.lock)
[[ ! -f desktop/Cargo.lock ]] || files+=(desktop/Cargo.lock)
[[ ! -f docs/go2rtc-LICENSE ]] || files+=(docs/go2rtc-LICENSE)
for f in "${files[@]}"; do
  [[ -f $f && ! -L $f ]] || { echo "Missing/non-regular source file: $f" >&2; exit 1; }
  install -D -m 0600 "$f" "$scan/$f"
done
gitleaks dir "$scan" --redact=100 --no-banner
# Check source and binary metadata for the invoking user's home path without displaying matches.
# This is a limited heuristic, not a proof of absence of private information.
if [[ ${HOME:-} == /home/* ]] && grep -R -F -- "$HOME/" "$scan" >/dev/null; then
  echo 'Private home path detected in source. Do not commit.' >&2; exit 1
fi
if git rev-parse --verify HEAD >/dev/null 2>&1; then gitleaks git . --redact=100 --no-banner; fi
printf '%s\n' 'Allowlisted source scan passed. Git history and all release artifacts still require manual review.'
