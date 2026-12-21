#!/usr/bin/env bash
# Download the pinned upstream tarball (cached), verify it and extract the Wine tree to build/src.
source "$(dirname "$0")/lib.sh"

version="$(toml_get version)"
sha="$(toml_get sha256)"
tarball="$cache/sources-$version.tar.gz"

mkdir -p "$cache"
if [ ! -f "$tarball" ] || ! echo "$sha  $tarball" | shasum -a 256 -c --status; then
    template="${UPSTREAM_URL_TEMPLATE:?set UPSTREAM_URL_TEMPLATE to the source tarball URL ({version} is replaced)}"
    url="${template//\{version\}/$version}"
    log "downloading $version"
    curl -fsSL --retry 3 -o "$tarball.part" "$url"
    mv "$tarball.part" "$tarball"
fi
echo "$sha  $tarball" | shasum -a 256 -c --status || { log "sha256 mismatch for $tarball"; exit 1; }

log "extracting Wine tree"
rm -rf "$src"
mkdir -p "$src"
tar -xzf "$tarball" -C "$src" --strip-components 2 sources/wine
log "Wine tree: $(cat "$src/VERSION")"
