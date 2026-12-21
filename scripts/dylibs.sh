# Runtime dylibs from build/deps that Wine dlopens by leaf name. Sourced after lib.sh.
# Kept out of lib.sh so that changing it does not invalidate the CI deps cache.

runtime_libs=(libgnutls libnettle libhogweed libgmp libtasn1 libfreetype libMoltenVK libinotify)

# fix_wineserver_refs DIR: wineserver links libinotify by its build/deps path; point it at
# DIR/lib instead (DIR is a dist or runtime root).
fix_wineserver_refs() {
    local ws="$1/bin/wineserver" ref
    [ -f "$ws" ] || return 0
    for ref in $(otool -L "$ws" | awk -v d="$deps/lib/" 'NR>1 && index($1, d) == 1 {print $1}'); do
        install_name_tool -change "$ref" "@executable_path/../lib/${ref##*/}" "$ws"
        codesign -s - -f "$ws" 2>/dev/null
    done
    return 0
}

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
            for ref in $(otool -L "$tmp/$name" | awk -v d="$deps/lib/" 'NR>1 && index($1, d) == 1 {print $1}'); do
                install_name_tool -change "$ref" "@loader_path/${ref##*/}" "$tmp/$name" 2>/dev/null
            done
            codesign -s - -f "$tmp/$name" 2>/dev/null
            cmp -s "$tmp/$name" "$dest/$name" || cp "$tmp/$name" "$dest/$name"
        done
    done
    rm -rf "$tmp"
}
