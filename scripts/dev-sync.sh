#!/usr/bin/env bash
# Rebuild Wine incrementally and sync it into the local kadeh runtime.
#
#   scripts/dev-sync.sh                       # full incremental make
#   scripts/dev-sync.sh dlls/winemac.drv/all  # only the given make targets
#
# The first run installs the runtime with `kadeh runtime install`. Later runs
# copy only changed files into it. D3DMetal (lib64/apple_gptk) is copied from
# another installed kadeh runtime that has it, or from KW_GPTK_DIR; it stays
# local and is never part of the build output or a release.
#
# Env: KW_RUNTIME (default kadeh-wine-dev), KADEH_HOME, KW_GPTK_DIR.
source "$(dirname "$0")/lib.sh"

name="${KW_RUNTIME:-kadeh-wine-dev}"
home="${KADEH_HOME:-$HOME/Library/Application Support/kadeh}"
runtime="$home/runtimes/$name"

[ -f "$obj/Makefile" ] || { log "no build in $obj, run scripts/build.sh first"; exit 1; }

export DYLD_FALLBACK_LIBRARY_PATH="$deps/lib"
if command -v ccache >/dev/null 2>&1; then
    export CCACHE_DIR="${CCACHE_DIR:-$root/.ccache}" CCACHE_BASEDIR="${CCACHE_BASEDIR:-$root}"
    export CCACHE_SLOPPINESS="${CCACHE_SLOPPINESS:-time_macros,include_file_mtime,include_file_ctime,file_stat_matches}"
    export CCACHE_COMPILERCHECK="${CCACHE_COMPILERCHECK:-content}"
fi

log "make ${*:-all}"
make -C "$obj" -j"$jobs" -s "$@"
make -C "$obj" -s install-lib >/dev/null
[ -e "$dist/bin/wine" ] || ln -s ../lib/wine/x86_64-unix/wine "$dist/bin/wine"

# Runtime libraries Wine dlopens by leaf name through DYLD_FALLBACK_LIBRARY_PATH (runtime lib/).
dylibs=()
for f in "$deps"/lib/lib{gnutls,nettle,hogweed,gmp,tasn1,freetype,MoltenVK}*.dylib; do
    [ -f "$f" ] && dylibs+=("$f")
done

find_gptk() {
    if [ -n "${KW_GPTK_DIR:-}" ]; then
        echo "$KW_GPTK_DIR"
        return
    fi
    local d
    for d in "$home"/runtimes/*/lib64/apple_gptk; do
        case "$d" in "$runtime"/*) continue ;; esac
        [ -f "$d/external/libd3dshared.dylib" ] && { echo "$d"; return; }
    done
}

if [ ! -d "$runtime" ]; then
    stage="$root/build/$name"
    rm -rf "$stage"
    log "stage $stage"
    cp -c -R "$dist" "$stage"
    cp -c -L "${dylibs[@]}" "$stage/lib/"
    gptk="$(find_gptk)"
    if [ -n "$gptk" ]; then
        log "D3DMetal from $gptk"
        mkdir -p "$stage/lib64"
        cp -c -R "$gptk" "$stage/lib64/apple_gptk"
    else
        log "no D3DMetal found; set KW_GPTK_DIR to a lib64/apple_gptk directory"
    fi
    kadeh runtime install --dir "$stage"
    rm -rf "$stage"
else
    log "sync into $runtime"
    rsync -a --checksum "$dist/" "$runtime/"
    # macOS openrsync exits 23 on symlinked source files with -L, so copy by hand.
    for f in "${dylibs[@]}"; do
        cmp -s "$f" "$runtime/lib/${f##*/}" || cp -L "$f" "$runtime/lib/"
    done
fi
log "runtime $name ready: $runtime"
