#!/usr/bin/env bash
# Pack build/dist plus the runtime dylibs from build/deps as
# kadeh-wine-<label>-x86_64-apple-darwin.tar.gz and a .sha256 file.
# Usage: package.sh LABEL OUTDIR
source "$(dirname "$0")/lib.sh"

label="${1:?usage: package.sh LABEL OUTDIR}"
out="${2:?usage: package.sh LABEL OUTDIR}"
name="kadeh-wine-$label-x86_64-apple-darwin.tar.gz"

# Wine dlopens these by leaf name; the runtime's lib/ is on DYLD_FALLBACK_LIBRARY_PATH.
# Their ids and cross references become @loader_path so they find each other there.
libs=(libgnutls libnettle libhogweed libgmp libtasn1 libfreetype libMoltenVK)
for l in "${libs[@]}"; do
    for f in "$deps"/lib/"$l".*dylib; do
        [ -L "$f" ] && continue
        cp "$f" "$dist/lib/"
    done
done
for f in "$dist"/lib/lib*.dylib; do
    install_name_tool -id "@loader_path/$(basename "$f")" "$f" 2>/dev/null
    otool -L "$f" | awk 'NR>1 {print $1}' | grep "^$deps/lib/" | while read -r ref; do
        install_name_tool -change "$ref" "@loader_path/$(basename "$ref")" "$f" 2>/dev/null
    done
    codesign -s - -f "$f" 2>/dev/null
done

mkdir -p "$out"
cp "$root/LICENSE" "$root/upstream.toml" "$dist/"
tar -C "$dist" -czf "$out/$name" .
(cd "$out" && shasum -a 256 "$name" >"$name.sha256")
log "$out/$name"
