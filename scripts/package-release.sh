#!/usr/bin/env bash
set -euo pipefail

# With only the binary argument, CI checks the build against the manifest.
# Release jobs also supply the tag, architecture and output directory.
binary=${1:?missing binary}
version=$(python3 -c 'import json; print(json.load(open(".release-please-manifest.json"))["."])')
reported=$("$binary" --version)
if [[ "$reported" != "aerospace-invader $version" ]]; then
    echo "Expected version $version from the manifest, got $reported" >&2
    exit 1
fi
if [[ $# == 1 ]]; then exit 0; fi

tag=${2:?missing tag}
arch=${3:?missing architecture}
out=${4:?missing output directory}
if [[ "$tag" != "v$version" || "$(lipo -archs "$binary")" != "$arch" ]]; then
    echo "Expected $tag for $arch, got $reported for $(lipo -archs "$binary")" >&2
    exit 1
fi
mkdir -p "$out"
archive="$out/aerospace-invader-$tag-darwin-$arch.tar.gz"
COPYFILE_DISABLE=1 tar -czf "$archive" -C "$(dirname "$binary")" aerospace-invader
shasum -a 256 "$archive"
