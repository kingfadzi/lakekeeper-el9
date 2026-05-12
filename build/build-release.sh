#!/usr/bin/env bash
#
# Lab-side build & release script for lakekeeper-el9.
#
# Lakekeeper ships a static Rust binary on GitHub Releases. This script
# just repackages the upstream Linux x86_64 tarball as our own release
# asset so on-prem only needs to know one URL pattern.
#
# Required:
#   LAKEKEEPER_VERSION   upstream release version WITHOUT the `v` (e.g. 0.11.6)
#   gh CLI on PATH; GitHub PAT in GITHUB_API_TOKEN (or GH_TOKEN / GITHUB_TOKEN)
#                        with `repo` scope.
#   docker logged in to $REGISTRY (SKIP_PUSH=1 to bypass).
#
# Optional env (defaults shown):
#   GH_REPO=kingfadzi/lakekeeper-el9
#   UPSTREAM_REPO=lakekeeper/lakekeeper
#   REGISTRY=docker.butterflycluster.com
#   REGISTRY_IMAGE=${REGISTRY}/lakekeeper/lakekeeper
#   RUNTIME_BASE_IMAGE=almalinux:9
#   SKIP_PUSH=0          set to 1 to skip docker push
#   SKIP_RELEASE=0       set to 1 to skip gh release upload
#   AUTO_INIT_REPO=1     0 to fail instead of seeding empty repo

set -euo pipefail

: "${LAKEKEEPER_VERSION:?LAKEKEEPER_VERSION is required (e.g. 0.11.6)}"
: "${GH_REPO:=kingfadzi/lakekeeper-el9}"
: "${UPSTREAM_REPO:=lakekeeper/lakekeeper}"
: "${REGISTRY:=docker.butterflycluster.com}"
: "${REGISTRY_IMAGE:=${REGISTRY}/lakekeeper/lakekeeper}"
: "${RUNTIME_BASE_IMAGE:=almalinux:9}"
: "${SKIP_PUSH:=0}"
: "${SKIP_RELEASE:=0}"
: "${AUTO_INIT_REPO:=1}"

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="${REPO_ROOT}/dist"

TAG="lakekeeper-v${LAKEKEEPER_VERSION}-el9"
UPSTREAM_TAR="lakekeeper-x86_64-unknown-linux-gnu.tar.gz"
UPSTREAM_URL="https://github.com/${UPSTREAM_REPO}/releases/download/v${LAKEKEEPER_VERSION}/${UPSTREAM_TAR}"
RUNTIME_TAR="lakekeeper-${LAKEKEEPER_VERSION}-el9.tar.gz"
RUNTIME_IMAGE_TAG="${REGISTRY_IMAGE}:${LAKEKEEPER_VERSION}-el9"
RELEASE_BASE_URL="https://github.com/${GH_REPO}/releases/download"

die() { echo "ERROR: $*" >&2; exit 1; }
say() { echo ">>> $*"; }

# --- preflight --------------------------------------------------------------

say "[0/4] Preflight"

[ -f "$REPO_ROOT/Dockerfile.runtime" ] || die "missing $REPO_ROOT/Dockerfile.runtime"
command -v curl >/dev/null               || die "curl not on PATH"
command -v tar >/dev/null                || die "tar not on PATH"

if [ "$SKIP_RELEASE" != "1" ]; then
  command -v gh >/dev/null || die "gh CLI not on PATH (install or set SKIP_RELEASE=1)"
  export GH_TOKEN="${GH_TOKEN:-${GITHUB_API_TOKEN:-${GITHUB_TOKEN:-}}}"
  [ -n "$GH_TOKEN" ] || die "no GitHub token (set GITHUB_API_TOKEN, GH_TOKEN, or GITHUB_TOKEN)"

  if ! gh repo view "$GH_REPO" --json name >/dev/null 2>&1; then
    die "repo $GH_REPO not found or not accessible with this token"
  fi
  if ! gh api "/repos/${GH_REPO}/commits?per_page=1" >/dev/null 2>&1; then
    if [ "$AUTO_INIT_REPO" = "1" ]; then
      say "    repo $GH_REPO is empty, seeding with README"
      readme=$(printf '# %s\n\nRepackaged Lakekeeper (Iceberg REST catalog) binary for AlmaLinux 9 / RHEL 9.\n' "${GH_REPO##*/}" | base64 -w0)
      gh api -X PUT "/repos/${GH_REPO}/contents/README.md" \
        -f message="init: seed repo so releases can be created" \
        -f content="$readme" >/dev/null
    else
      die "repo $GH_REPO is empty -- seed it or set AUTO_INIT_REPO=1"
    fi
  fi
fi

# --- prep dist --------------------------------------------------------------

rm -rf "$DIST"
mkdir -p "$DIST"

# --- download upstream ------------------------------------------------------

say "[1/4] Downloading lakekeeper ${LAKEKEEPER_VERSION} from ${UPSTREAM_REPO}"
curl -fsSL --progress-bar "${UPSTREAM_URL}" -o "${DIST}/${UPSTREAM_TAR}"

# Verify it's a sane tarball.
tar -tzf "${DIST}/${UPSTREAM_TAR}" | grep -q '^lakekeeper$' \
  || die "upstream tarball does not contain a 'lakekeeper' binary at root"

# --- repackage --------------------------------------------------------------

say "[2/4] Repackaging as ${RUNTIME_TAR}"
mv "${DIST}/${UPSTREAM_TAR}" "${DIST}/${RUNTIME_TAR}"

ORIG_SIZE=$(du -h "${DIST}/${RUNTIME_TAR}" | cut -f1)
say "    size: ${ORIG_SIZE}"

# --- SHA256 -----------------------------------------------------------------

say "[3/4] Generating SHA256SUMS"
( cd "$DIST" && sha256sum "$RUNTIME_TAR" > SHA256SUMS )
cat "${DIST}/SHA256SUMS"

# --- release ----------------------------------------------------------------

if [ "$SKIP_RELEASE" = "1" ]; then
  say "[4/4] SKIP_RELEASE=1, skipping gh release upload"
else
  say "[4/4] Publishing GitHub release $TAG to $GH_REPO"
  if gh release view "$TAG" --repo "$GH_REPO" >/dev/null 2>&1; then
    echo "    release $TAG exists, reusing"
  else
    gh release create "$TAG" \
      --repo "$GH_REPO" \
      --title "Lakekeeper ${LAKEKEEPER_VERSION} (EL9 prebuilt)" \
      --notes "Repackaged Lakekeeper ${LAKEKEEPER_VERSION} Linux x86_64 binary. Same bytes as upstream's lakekeeper-x86_64-unknown-linux-gnu.tar.gz."
  fi
  gh release upload "$TAG" \
    --repo "$GH_REPO" \
    --clobber \
    "$DIST/$RUNTIME_TAR" \
    "$DIST/SHA256SUMS"
fi

# --- runtime image ----------------------------------------------------------

say "Building runtime image $RUNTIME_IMAGE_TAG (pulls from $RELEASE_BASE_URL)"
TARBALL_SHA256=$(awk -v t="$RUNTIME_TAR" '$2 == t {print $1}' "$DIST/SHA256SUMS")
[ -n "$TARBALL_SHA256" ] || die "could not extract sha for $RUNTIME_TAR from SHA256SUMS"
docker build \
  -f "$REPO_ROOT/Dockerfile.runtime" \
  --build-arg RUNTIME_BASE_IMAGE="$RUNTIME_BASE_IMAGE" \
  --build-arg LAKEKEEPER_VERSION="$LAKEKEEPER_VERSION" \
  --build-arg RELEASE_BASE_URL="$RELEASE_BASE_URL" \
  --build-arg RUNTIME_TARBALL_SHA256="$TARBALL_SHA256" \
  -t "$RUNTIME_IMAGE_TAG" \
  "$REPO_ROOT"

if [ "$SKIP_PUSH" = "1" ]; then
  say "SKIP_PUSH=1, skipping docker push"
else
  say "Pushing $RUNTIME_IMAGE_TAG"
  docker push "$RUNTIME_IMAGE_TAG"
fi

say "Done."
echo "    Release : https://github.com/${GH_REPO}/releases/tag/${TAG}"
echo "    Image   : ${RUNTIME_IMAGE_TAG}"
