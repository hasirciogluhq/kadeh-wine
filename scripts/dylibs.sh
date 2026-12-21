# Runtime dylibs from build/deps that Wine dlopens by leaf name. Sourced after lib.sh.
# Kept out of lib.sh so that changing it does not invalidate the CI deps cache.

runtime_libs=(libgnutls libnettle libhogweed libgmp libtasn1 libfreetype libMoltenVK)

# copy_runtime_dylibs DEST: copy every name of each runtime dylib (symlinks resolved, since
# libraries reference versioned names such as libnettle.8.dylib) into DEST and rewrite
# their ids and cross references to @loader_path, so they load from DEST only.
# Files that are already identical are left alone.
copy_runtime_dylibs() {
    local dest="$1" l f name tmp ref
    tmp="$(mktemp -d)"
    for l in "${runtime_libs[@]}"; do
        for f in "$deps"/lib/"$l".*dylib; do
            [ -e "$f" ] || continue
            name="${f##*/}"
            cp -L "$f" "$tmp/$name"
            chmod u+w "$tmp/$name"
            install_name_tool -id "@loader_path/$name" "$tmp/$name" 2>/dev/null
            otool -L "$tmp/$name" | awk 'NR>1 {print $1}' | grep "^$deps/lib/" | while read -r ref; do
                install_name_tool -change "$ref" "@loader_path/${ref##*/}" "$tmp/$name" 2>/dev/null
            done
            codesign -s - -f "$tmp/$name" 2>/dev/null
            cmp -s "$tmp/$name" "$dest/$name" || cp "$tmp/$name" "$dest/$name"
        done
    done
    rm -rf "$tmp"
}
