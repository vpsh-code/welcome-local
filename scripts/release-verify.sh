#!/usr/bin/env bash
# Bounded, read-only local release artifact checks. Does not launch services.
set -euo pipefail
umask 077
fail(){ printf 'FAIL: %s\n' "$*" >&2; exit 1; }
[[ $# == 1 && -d $1 ]] || fail 'Usage: scripts/release-verify.sh ARTIFACT_DIRECTORY'
root=$(cd -- "$1" && pwd -P)
[[ ! -L $1 ]] || fail 'Artifact directory must not be a symlink'
find "$root" -type f -print0 | sort -z | while IFS= read -r -d '' f; do
 case "$f" in
  *.tar.gz|*.tgz)
   tar -tzf "$f" >/dev/null || fail "Unreadable gzip tar archive: ${f##*/}"
   if tar -tzf "$f" | grep -E '(^/|(^|/)\.\./|(^|/)(\.ssh|\.config|netatmo.*\.ya?ml)(/|$))' >/dev/null; then fail "Suspicious path or runtime configuration in archive: ${f##*/}"; fi;;
  *.tar) tar -tf "$f" >/dev/null || fail "Unreadable tar archive: ${f##*/}";;
  *.deb)
   dpkg-deb --info "$f" >/dev/null || fail "Invalid DEB: ${f##*/}"
   dpkg-deb --contents "$f" | grep -E '(^|[[:space:]])[^[:space:]]*\.(service|timer)([[:space:]]|$)' >/dev/null || fail "DEB has no systemd unit: ${f##*/}";;
  *.rpm)
   command -v rpm >/dev/null || fail 'rpm utility required to inspect RPM artifacts'
   rpm -qip "$f" >/dev/null || fail "Invalid RPM: ${f##*/}"
   rpm -qlp "$f" | grep -E '\.service$' >/dev/null || fail "RPM has no systemd unit: ${f##*/}";;
 esac
done
while IFS= read -r -d '' f; do
 case "$f" in *.sha256|SHA256SUMS) (cd "$(dirname -- "$f")" && sha256sum --check --strict "${f##*/}") || fail "Checksum manifest failed: ${f##*/}";; esac
done < <(find "$root" -type f \( -name '*.sha256' -o -name SHA256SUMS \) -print0)
if find "$root" -type f -perm /0111 -print -quit | grep -q .; then
 printf 'Executable files found:\n'
 find "$root" -type f -perm /0111 -printf '%P\t%m\t%s bytes\n' | sort
else printf 'NOTE: no executable files found\n'; fi
printf 'PASS: archive structure, available package metadata and checksum manifests validated.\n'
printf 'NOTE: this script does not install packages, start services, prove dependency closure, scan full history, or test camera media.\n'
