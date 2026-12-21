#!/usr/bin/env bash
# Pack build/dist plus the runtime dylibs from build/deps as
# kadeh-wine-<label>-x86_64-apple-darwin.tar.gz and a .sha256 file.
# Usage: package.sh LABEL OUTDIR
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/dylibs.sh"

label="${1:?usage: package.sh LABEL OUTDIR}"
out="${2:?usage: package.sh LABEL OUTDIR}"
name="kadeh-wine-$label-x86_64-apple-darwin.tar.gz"

# Wine dlopens these by leaf name; the runtime's lib/ is on DYLD_FALLBACK_LIBRARY_PATH.
copy_runtime_dylibs "$dist/lib"

mkdir -p "$out"
cp "$root/LICENSE" "$root/upstream.toml" "$dist/"
tar -C "$dist" -czf "$out/$name" .
(cd "$out" && shasum -a 256 "$name" >"$name.sha256")
log "$out/$name"
