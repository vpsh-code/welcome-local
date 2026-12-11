# Release artifact verification

Run the bounded local structural checks against a directory containing only candidate artifacts and their checksum manifests:

```sh
scripts/release-verify.sh /absolute/path/to/artifacts
```

The script validates archive listing, DEB/RPM metadata when those formats are present, systemd unit presence, and supplied SHA-256 manifests. It does not install packages, execute untrusted binaries, start services, prove dynamic library dependency closure, scan Git history, or validate camera media.

## Required provenance record

For each artifact, record:

- exact source revision and whether the tree was clean;
- architecture and target OS baseline;
- whether built from source, reused from a previously verified runtime, or repacked from an existing OCI archive;
- hashes of all binary payloads and final artifacts;
- pinned toolchains, upstream revisions, patches and their hashes;
- dependency inventory and licenses, including FFmpeg/GPL obligations and audio model redistribution rights;
- actual Docker, Podman, native, emulated or physical test environment;
- test procedure, result and limitations.

Artifact reuse proves byte integrity against a supplied manifest; it does not prove full source reproducibility or that the original build inputs are complete. A repacked OCI image has OCI interoperability evidence only unless it was loaded and run with Docker Engine. Keep experimental logs and camera runtime configurations out of release artifacts. Public release remains blocked until privacy, security, licensing, hardware acceptance and clean-source rebuild requirements are resolved.
