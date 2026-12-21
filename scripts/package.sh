#!/usr/bin/env bash
# Pack build/dist as kadeh-wine-<label>-x86_64-apple-darwin.tar.gz plus a .sha256 file.
# Usage: package.sh LABEL OUTDIR
source "$(dirname "$0")/lib.sh"

label="${1:?usage: package.sh LABEL OUTDIR}"
out="${2:?usage: package.sh LABEL OUTDIR}"
name="kadeh-wine-$label-x86_64-apple-darwin.tar.gz"

mkdir -p "$out"
cp "$root/LICENSE" "$root/upstream.toml" "$dist/"
tar -C "$dist" -czf "$out/$name" .
(cd "$out" && shasum -a 256 "$name" >"$name.sha256")
log "$out/$name"
