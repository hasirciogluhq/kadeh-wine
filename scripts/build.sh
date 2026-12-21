#!/usr/bin/env bash
# Configure and build wine/ out of tree in build/obj (wow64: i386 + x86_64 PE with llvm-mingw,
# x86_64 unix), then install into build/dist. Needs scripts/deps.sh first. Uses ccache.
source "$(dirname "$0")/lib.sh"

jobs="${JOBS:-$(sysctl -n hw.ncpu)}"
launcher=""
if command -v ccache >/dev/null 2>&1; then
    launcher="ccache "
fi

export PKG_CONFIG_PATH="$deps/lib/pkgconfig"
export DYLD_FALLBACK_LIBRARY_PATH="$deps/lib"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-12.0}"

mkdir -p "$obj"
cd "$obj"
if [ ! -f Makefile ] || [ "${RECONFIGURE:-0}" = 1 ]; then
    log "configure"
    # Xcode's clang by absolute path: llvm-mingw on PATH ships its own `clang`.
    "$src/configure" \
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
        CC="${launcher}/usr/bin/clang" \
        CXX="${launcher}/usr/bin/clang++" \
        OBJC="${launcher}/usr/bin/clang" \
        CPPFLAGS="-I$deps/include" \
        LDFLAGS="-L$deps/lib" \
        x86_64_CC="${launcher}x86_64-w64-mingw32-clang" \
        i386_CC="${launcher}i686-w64-mingw32-clang"
fi

log "make -j$jobs"
make -j"$jobs" -s

log "install to $dist"
rm -rf "$dist"
make install -s >/dev/null
"$dist/bin/wine" --version
