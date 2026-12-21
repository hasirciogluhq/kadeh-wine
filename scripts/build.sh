#!/usr/bin/env bash
# Configure and build wine/ out of tree in build/obj (wow64: i386 + x86_64 PE with mingw-w64 gcc,
# x86_64 unix), then install into build/dist. Needs scripts/deps.sh first. Uses ccache.
source "$(dirname "$0")/lib.sh"
source "$(dirname "$0")/dylibs.sh"
source "$(dirname "$0")/rust.sh"

launcher=""
if command -v ccache >/dev/null 2>&1; then
    launcher="ccache "
    # Paths relative to the checkout, so the cache survives moving or recloning it.
    export CCACHE_DIR="${CCACHE_DIR:-$root/.ccache}"
    export CCACHE_BASEDIR="${CCACHE_BASEDIR:-$root}"
    export CCACHE_SLOPPINESS="${CCACHE_SLOPPINESS:-time_macros,include_file_mtime,include_file_ctime,file_stat_matches}"
    export CCACHE_COMPILERCHECK="${CCACHE_COMPILERCHECK:-content}"
fi

# PE compiler: mingw-w64 gcc when present. clang stores BOOLEAN arguments with a byte write and
# leaves the upper bits of the slot undefined (allowed by the Windows ABI), while the clang-built
# unix side assumes they are zero-extended; a garbage `restart` made NtQueryDirectoryObject
# restart on every call, so GetLogicalDrives never returned and Steam hung at "loading user data".
# llvm-mingw on PATH ships *-mingw32-gcc wrappers that are clang, so find a real GCC by its version.
find_gcc() {
    local IFS=: dir
    for dir in $PATH; do
        [ -x "$dir/$1" ] && "$dir/$1" --version 2>/dev/null | head -1 | grep -q "(GCC)" && { echo "$dir/$1"; return; }
    done
}
pe_cc_x86_64="${PE_CC_X86_64:-$(find_gcc x86_64-w64-mingw32-gcc)}"
pe_cc_i386="${PE_CC_I386:-$(find_gcc i686-w64-mingw32-gcc)}"
if [ -z "$pe_cc_x86_64" ] || [ -z "$pe_cc_i386" ]; then
    pe_cc_x86_64=x86_64-w64-mingw32-clang
    pe_cc_i386=i686-w64-mingw32-clang
else
    # winebuild runs <target>-as/-ld/-dlltool from PATH; they must be GCC's binutils.
    PATH="$(dirname "$pe_cc_x86_64"):$PATH"
    export PATH
fi

export PKG_CONFIG_PATH="$deps/lib/pkgconfig"
export DYLD_FALLBACK_LIBRARY_PATH="$deps/lib"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-12.0}"

# A cross build needs Wine's build tools (winebuild, widl, wrc, ...) for the build machine.
tools_args=()
if [ "$cross" = 1 ]; then
    tools="$root/build/tools"
    mkdir -p "$tools"
    if [ ! -f "$tools/Makefile" ]; then
        log "configure native tools"
        # aarch64 macOS configure insists on a PE compiler; llvm-mingw on PATH satisfies it.
        # FreeType: sfnt2fon builds the bitmap fonts.
        (cd "$tools" && PKG_CONFIG_PATH="$deps/native/lib/pkgconfig" "$src/configure" --without-x \
            --without-gnutls --without-vulkan --disable-tests CC="${launcher}/usr/bin/clang" >/dev/null)
    fi
    log "build native tools"
    make -C "$tools" -j"$jobs" -s __tooldeps__
    tools_args=(--with-wine-tools="$tools")
fi

build_rust

mkdir -p "$obj"
cd "$obj"
# A build configured before the Rust libraries existed lacks their -L path.
reconfigure="${RECONFIGURE:-0}"
[ -f Makefile ] && ! grep -q -- "-L$rust_lib_dir" Makefile && reconfigure=1
# A new PE compiler needs every PE object rebuilt; make does not track the compiler.
if [ -f Makefile ] && ! grep -q "^x86_64_CC = ${launcher}${pe_cc_x86_64}\$" Makefile; then
    log "PE compiler changed: removing PE objects"
    find . -type d \( -name x86_64-windows -o -name i386-windows \) -prune -exec rm -rf {} +
    reconfigure=1
fi
if [ ! -f Makefile ] || [ "$reconfigure" = 1 ]; then
    log "configure"
    # Xcode's clang by absolute path: llvm-mingw on PATH ships its own `clang`.
    "$src/configure" \
        ${host_args[@]+"${host_args[@]}"} \
        ${tools_args[@]+"${tools_args[@]}"} \
        --prefix="$dist" \
        --enable-archs=i386,x86_64 \
        --disable-tests \
        --with-coreaudio \
        --with-freetype \
        --with-gnutls \
        --with-mingw \
        --with-vulkan \
        --without-alsa \
        --without-capi \
        --without-dbus \
        --without-gettext \
        --without-gphoto \
        --without-gstreamer \
        --without-krb5 \
        --without-netapi \
        --without-oss \
        --without-pulse \
        --without-sane \
        --without-sdl \
        --without-udev \
        --without-usb \
        --without-v4l2 \
        --without-wayland \
        --without-x \
        CC="${launcher}${host_cc}" \
        CXX="${launcher}${host_cxx}" \
        OBJC="${launcher}${host_cc}" \
        CPPFLAGS="-I$deps/include" \
        LDFLAGS="-L$deps/lib -L$rust_lib_dir" \
        x86_64_CC="${launcher}${pe_cc_x86_64}" \
        i386_CC="${launcher}${pe_cc_i386}"
fi

log "make -j$jobs"
make -j"$jobs" -s

log "install to $dist"
rm -rf "$dist"
make install -s >/dev/null
fix_wineserver_refs "$dist"
# The vendor tree installs the loader only as lib/wine/x86_64-unix/wine; kadeh starts bin/wine.
[ -e "$dist/bin/wine" ] || ln -s ../lib/wine/x86_64-unix/wine "$dist/bin/wine"
"$dist/bin/wine" --version
