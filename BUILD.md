# Build & release notes

## Release artifact

Tarball name: `lakekeeper-<VERSION>-el9.tar.gz`.

Contents: a single file at the root, `lakekeeper` (the upstream
x86_64-unknown-linux-gnu binary, byte-identical). No conf templates, no
license file — the repackage is purely a rename + SHA so the on-prem
runtime image has one canonical URL pattern matching the other -el9
siblings.

Re-running `build-release.sh` with the same `LAKEKEEPER_VERSION`
re-downloads from upstream, re-publishes with `--clobber`, and rebuilds
the image. The image build pins `RUNTIME_TARBALL_SHA256` so BuildKit
invalidates when content changes under an unchanged URL.

## Upstream version compatibility

Lakekeeper releases on GitHub at https://github.com/lakekeeper/lakekeeper.
We pin to a specific release (currently 0.11.6) and bump deliberately.
Any release with an `lakekeeper-x86_64-unknown-linux-gnu.tar.gz` asset
that contains exactly one file `lakekeeper` at the tarball root will
work without script changes.

## glibc requirement

The upstream binary needs glibc 2.34+ (it imports up-to `GLIBC_2.34`
from libm/libc). EL9 ships glibc 2.34, so it works. EL8 / older
distros do not.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `version 'GLIBC_2.34' not found` on container startup | Base image is too old (RHEL 8 / older). Bump to EL9. |
| `lakekeeper migrate` fails with "permission denied" on the data dir | Volume mount permissions. Lakekeeper writes nothing to disk by default — it lives in Postgres. If you see this, check whether `RUST_LOG=debug` reveals a path it's trying to write. |
| `/health` returns 503 | Postgres connection failing. Check `LAKEKEEPER__PG_*` env vars and that `lakekeeper migrate` ran on first boot. |
| Image builds but the binary segfaults at start | glibc mismatch (rare on EL9 -- usually only happens on UBI minimal). Try `dnf -y install glibc-langpack-en` to pull a more complete glibc. |
