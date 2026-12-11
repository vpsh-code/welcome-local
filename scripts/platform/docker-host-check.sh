#!/usr/bin/env bash
# Read-only host capability report for Docker based Welcome Local deployments.
set -u
redact() { sed -E 's#(://[^:/[:space:]]+):[^@/[:space:]]+@#\1:[REDACTED]@#g; s#(password|token|secret|pin)([=:][[:space:]]*)[^[:space:]]+#\1\2[REDACTED]#Ig'; }
report() { printf '%-28s %s\n' "$1" "$2"; }
os=$(uname -s 2>/dev/null || echo unknown)
arch=$(uname -m 2>/dev/null || echo unknown)
report 'Host OS' "$os"
report 'Host architecture' "$arch"
if command -v docker >/dev/null 2>&1; then
  report 'Docker CLI' "available ($(docker --version 2>/dev/null | head -1 | redact))"
  if docker info --format '{{.OSType}}/{{.Architecture}}' >/dev/null 2>&1; then
    engine=$(docker info --format '{{.OSType}}/{{.Architecture}}' 2>/dev/null | redact)
    report 'Docker engine' "reachable ($engine)"
    case "$engine" in linux/*) ;; *) report 'Linux containers' 'unavailable; switch Docker to Linux containers';; esac
  else report 'Docker engine' 'unavailable or access denied; check Docker Desktop/daemon and account permissions'; fi
else report 'Docker CLI' 'missing'; report 'Docker engine' 'not checked'; fi
case "$arch" in x86_64|amd64) report 'Artifact architecture' 'AMD64 host';; aarch64|arm64) report 'Artifact architecture' 'ARM64 host; use a linux/arm64 image only if one is published';; *) report 'Artifact architecture' 'unknown; select a matching image manifest';; esac
case "$os" in
 Linux)
  if command -v ip >/dev/null 2>&1; then if ip link show 2>/dev/null | grep -q MULTICAST; then report 'Multicast interface' 'at least one interface advertises multicast'; else report 'Multicast interface' 'no interface advertises multicast'; fi; else report 'Multicast interface' 'unknown (ip utility missing)'; fi
  if [[ -r /dev/bus/usb ]]; then report 'USB device nodes' 'directory readable'; elif [[ -d /dev/bus/usb ]]; then report 'USB device nodes' 'present but inaccessible'; else report 'USB device nodes' 'absent'; fi
  if command -v bluetoothctl >/dev/null 2>&1; then if bluetoothctl show >/dev/null 2>&1; then report 'Bluetooth adapter' 'BlueZ reports adapter access'; else report 'Bluetooth adapter' 'BlueZ exists but adapter access failed'; fi; elif [[ -d /sys/class/bluetooth ]]; then report 'Bluetooth adapter' 'kernel interface present; access unknown'; else report 'Bluetooth adapter' 'not detected'; fi
  report 'Container discovery' 'host networking may carry mDNS on native Linux; verify on the selected interface'
  report 'Bluetooth provisioning' 'not exposed by current Docker deployment; use Ethernet onboarding or existing credentials';;
 Darwin)
  report 'Multicast discovery' 'Docker Desktop Linux VM networking can limit LAN multicast; verify camera discovery from the container'
  report 'USB passthrough' 'Docker Desktop does not automatically pass host USB devices into Linux containers'
  report 'Bluetooth provisioning' 'not supported by the current Linux container interface; use Ethernet onboarding or existing credentials';;
 MINGW*|MSYS*|CYGWIN*|Windows_NT)
  report 'Multicast discovery' 'Docker Desktop VM networking can limit LAN multicast; verify camera discovery from the container'
  report 'USB passthrough' 'not available to Linux containers by default'
  report 'Bluetooth provisioning' 'not supported by the current Linux container interface; use Ethernet onboarding or existing credentials';;
 *) report 'Multicast discovery' 'platform-specific; verify mDNS delivery into Linux container'; report 'USB passthrough' 'platform-specific; not assumed'; report 'Bluetooth provisioning' 'not exposed by the current Docker deployment';;
esac
report 'Supported onboarding' 'camera Ethernet + DHCP + local HomeKit discovery + physical setup PIN'
report 'Existing credentials' 'mount the private application data directory; never copy it into an image or share it'
report 'Security' 'do not use --privileged or mount /var/run/docker.sock for camera access'
