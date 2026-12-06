#!/usr/bin/env bash
#
# Build an installable Mattermost plugin bundle without `make`.
# Works in Git Bash, WSL, Linux and macOS.
#
# Usage:
#   bash build-plugin.sh
#   GO=/path/to/go bash build-plugin.sh
#   PLATFORMS="linux/amd64 linux/arm64" bash build-plugin.sh
#
# The default PLATFORMS value matches the machine the plugin runs on in the
# reported error (Linux amd64). Use "PLATFORMS=all" to build every executable
# listed in plugin.json.
#
# Output:
#   dist/<plugin-id>-<version>.tar.gz
#
# Requires: go, node/npm, git, tar. Set GO if go is not on PATH.

set -euo pipefail

# Always work from the repository root, even when called from another directory.
cd "$(dirname "$0")"

GO="${GO:-go}"
if [ -x "$GO" ]; then
    GO_BIN="$GO"
else
    GO_BIN="$(command -v "$GO" 2>/dev/null || true)"
fi
if [ -z "${GO_BIN:-}" ] || [ ! -x "$GO_BIN" ]; then
    echo "error: Go not found. Install Go or set GO=/path/to/go." >&2
    exit 1
fi
# Make the Go path absolute so it still resolves after `cd server`.
GO_BIN="$(cd "$(dirname "$GO_BIN")" && pwd)/$(basename "$GO_BIN")"

NPM="${NPM:-npm}"
if ! command -v "$NPM" >/dev/null 2>&1; then
    echo "error: npm not found. Install Node.js or set NPM=/path/to/npm." >&2
    exit 1
fi
NPM_BIN="$(command -v "$NPM")"

PLATFORMS="${PLATFORMS:-linux/amd64}"
if [ "$PLATFORMS" = "all" ]; then
    PLATFORMS="linux/amd64 linux/arm64 darwin/amd64 darwin/arm64 windows/amd64"
fi

case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) MANIFEST_BIN="build/bin/manifest.exe" ;;
    *) MANIFEST_BIN="build/bin/manifest" ;;
esac

mkdir -p build/bin

echo "==> Building manifest tool"
BUILD_HASH="$(git rev-parse --short HEAD)"
BUILD_TAG="$(git describe --tags --match 'v*' --abbrev=0 2>/dev/null || true)"
LDFLAGS="-X main.BuildHashShort=${BUILD_HASH}"
if [ -n "$BUILD_TAG" ]; then
    LDFLAGS="${LDFLAGS} -X main.BuildTagLatest=${BUILD_TAG}"
fi
"$GO_BIN" build -ldflags "$LDFLAGS" -o "$MANIFEST_BIN" ./build/manifest

echo "==> Generating plugin manifests"
"$MANIFEST_BIN" apply

PLUGIN_ID="$("$MANIFEST_BIN" id)"
VERSION="$("$MANIFEST_BIN" version)"
if [ -z "$PLUGIN_ID" ] || [ -z "$VERSION" ]; then
    echo "error: could not read plugin id/version from plugin.json" >&2
    exit 1
fi
echo "    id=${PLUGIN_ID} version=${VERSION}"

echo "==> Building webapp"
if [ ! -d webapp/node_modules ]; then
    (cd webapp && "$NPM_BIN" ci)
fi
(cd webapp && "$NPM_BIN" run build)

echo "==> Building server (${PLATFORMS})"
rm -rf server/dist
mkdir -p server/dist
for target in $PLATFORMS; do
    os="${target%%/*}"
    arch="${target##*/}"
    name="plugin-${os}-${arch}"
    if [ "$os" = "windows" ]; then
        name="${name}.exe"
    fi
    echo "    ${os}/${arch} -> server/dist/${name}"
    (cd server && CGO_ENABLED=0 GOOS="$os" GOARCH="$arch" "$GO_BIN" build -trimpath -o "dist/${name}" .)
done

echo "==> Packaging"
rm -rf dist
mkdir -p "dist/${PLUGIN_ID}"
"$MANIFEST_BIN" dist

if [ -d assets ]; then
    cp -r assets "dist/${PLUGIN_ID}/"
fi
if [ -d public ]; then
    cp -r public "dist/${PLUGIN_ID}/"
fi

mkdir -p "dist/${PLUGIN_ID}/server"
cp -r server/dist "dist/${PLUGIN_ID}/server/dist"

mkdir -p "dist/${PLUGIN_ID}/webapp"
cp -r webapp/dist "dist/${PLUGIN_ID}/webapp/dist"

ARCHIVE="dist/${PLUGIN_ID}-${VERSION}.tar.gz"
tar -czf "$ARCHIVE" -C dist "$PLUGIN_ID"

echo
echo "Built: ${ARCHIVE}"
tar -tzf "$ARCHIVE" | grep -E 'plugin\.json$|plugin-[a-z0-9-]+$|main\.js$' || true
