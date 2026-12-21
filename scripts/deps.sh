#!/usr/bin/env bash
# Build dependencies into $deps (build/deps) without Homebrew: Homebrew has no x86_64
# bottles any more and builds from source, which takes far too long.
# - prebuilt: ccache, llvm-mingw (PE compiler), MoltenVK
# - from source: bison, gmp, nettle, libtasn1, gnutls, freetype, libinotify (shared, minimal features)
# Each step leaves a stamp, so a rerun (or a restored CI cache) skips finished steps.
source "$(dirname "$0")/lib.sh"

CCACHE_VER=4.14.4
LLVM_MINGW_VER=20261215
MOLTENVK_VER=1.4.2

mkdir -p "$deps"/{bin,lib,include} "$cache"
export PKG_CONFIG_PATH="$deps/lib/pkgconfig"
export CPPFLAGS="-I$deps/include"
export LDFLAGS="-L$deps/lib -Wl,-headerpad_max_install_names"
export DYLD_FALLBACK_LIBRARY_PATH="$deps/lib"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-12.0}"

# fetch URL SHA256: download into the cache once and print the path.
fetch() {
    local url="$1" sha="$2" file="$cache/$(basename "$1")"
    if ! echo "$sha  $file" | shasum -a 256 -c --status 2>/dev/null; then
        curl -fsSL --retry 3 -o "$file.part" "$url"
        mv "$file.part" "$file"
        echo "$sha  $file" | shasum -a 256 -c --status || { log "sha256 mismatch: $url"; exit 1; }
    fi
    echo "$file"
}

done_step() { [ -f "$deps/.stamp-$1" ]; }
mark() { touch "$deps/.stamp-$1"; }

# autotools NAME URL SHA256 [configure args...]: an x86_64 library (cross-built on arm64).
# With NATIVE=1 it is a build-machine tool instead (bison): under Rosetta it cannot run xcrun.
autotools() {
    local name="$1" url="$2" sha="$3"
    shift 3
    done_step "$name" && return
    log "building $name"
    local tarball work
    local -a target=(${host_args[@]+"${host_args[@]}"} CC="$host_cc" CXX="$host_cxx")
    if [ "${NATIVE:-0}" = 1 ]; then
        target=(CC=/usr/bin/clang CXX=/usr/bin/clang++)
    fi
    tarball="$(fetch "$url" "$sha")"
    work="$(mktemp -d)"
    tar -xf "$tarball" -C "$work" --strip-components 1
    (cd "$work" && ./configure --prefix="${PREFIX:-$deps}" --enable-shared --disable-static "${target[@]}" "$@" >/dev/null &&
        make -j"$jobs" >/dev/null && make install >/dev/null)
    rm -rf "$work"
    mark "$name"
}

if ! done_step ccache; then
    log "ccache $CCACHE_VER"
    t="$(fetch "https://github.com/ccache/ccache/releases/download/v$CCACHE_VER/ccache-$CCACHE_VER-darwin.tar.gz" \
        de1429cbcd37d761c5b01153aa99f6f7df7b9a6796d0bd6661bea72782954c72)"
    tar -xzf "$t" -C "$deps/bin" --strip-components 1 "ccache-$CCACHE_VER-darwin/ccache"
    mark ccache
fi

if ! done_step llvm-mingw; then
    log "llvm-mingw $LLVM_MINGW_VER"
    t="$(fetch "https://github.com/mstorsjo/llvm-mingw/releases/download/$LLVM_MINGW_VER/llvm-mingw-$LLVM_MINGW_VER-ucrt-macos-universal.tar.xz" \
        b4351e7d29b9b0a706802a29e9006b0c617e06608d8d781d521d463c783bf46c)"
    rm -rf "$deps/llvm-mingw"
    mkdir -p "$deps/llvm-mingw"
    tar -xJf "$t" -C "$deps/llvm-mingw" --strip-components 1
    mark llvm-mingw
fi

if ! done_step moltenvk; then
    log "MoltenVK $MOLTENVK_VER"
    t="$(fetch "https://github.com/KhronosGroup/MoltenVK/releases/download/v$MOLTENVK_VER/MoltenVK-macos.tar" \
        f95765a6229cb7b915990a2890ce12ebe36a730b021545d3d52ae69ce4c4024e)"
    work="$(mktemp -d)"
    tar -xf "$t" -C "$work"
    cp "$work/MoltenVK/MoltenVK/dynamic/dylib/macOS/libMoltenVK.dylib" "$deps/lib/"
    cp -R "$work/MoltenVK/MoltenVK/include/." "$deps/include/"
    rm -rf "$work"
    mark moltenvk
fi

NATIVE=1 autotools bison https://ftp.gnu.org/gnu/bison/bison-3.8.2.tar.xz \
    9bba0214ccf7f1079c5d59210045227bcf619519840ebfa80cd3849cff5a5bf2 \
    --disable-nls

# No CPU-specific assembly: the result runs under Rosetta 2 on other machines.
autotools gmp https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz \
    a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898 \
    --disable-assembly

autotools nettle https://ftp.gnu.org/gnu/nettle/nettle-3.10.2.tar.gz \
    fe9ff51cb1f2abb5e65a6b8c10a92da0ab5ab6eaf26e7fc2b675c45f1fb519b5 \
    --disable-documentation --disable-openssl --enable-fat

autotools libtasn1 https://ftp.gnu.org/gnu/libtasn1/libtasn1-4.20.0.tar.gz \
    92e0e3bd4c02d4aeee76036b2ddd83f0c732ba4cda5cb71d583272b23587a76c \
    --disable-doc

autotools gnutls https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-3.8.14.tar.xz \
    7e2d258071f5db9620aa7ff34259331d004f7beafa3eb18560cfaf60acfbf02a \
    --with-included-unistring --without-p11-kit --without-idn --without-brotli --without-zstd \
    --without-tpm --without-tpm2 --disable-doc --disable-tests --disable-tools --disable-cxx \
    --disable-guile --disable-nls

autotools freetype https://download.savannah.gnu.org/releases/freetype/freetype-2.15.0.tar.xz \
    93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5 \
    --without-harfbuzz --without-png --without-brotli --without-bzip2 --with-zlib=yes

# inotify on top of kqueue. Without it wineserver has no directory change notifications
# (ReadDirectoryChangesW), and Steam's UI never gets past "loading user data".
autotools libinotify https://github.com/libinotify-kqueue/libinotify-kqueue/releases/download/20240724/libinotify-20240724.tar.gz \
    5cc3fb7af407b17b7daa871cc98bb882716c4b5c296fadfb66bfe86c37cc599c \
    ac_cv_func_fdclosedir=no  # in the SDK since macOS 26.4, above our deployment target

# A cross build runs Wine's sfnt2fon on the build machine, which needs a native FreeType.
if [ "$cross" = 1 ]; then
    NATIVE=1 PREFIX="$deps/native" autotools freetype-native \
        https://download.savannah.gnu.org/releases/freetype/freetype-2.15.0.tar.xz \
        93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5 \
        --without-harfbuzz --without-png --without-brotli --without-bzip2 --with-zlib=yes
fi

log "dependencies ready in $deps"
