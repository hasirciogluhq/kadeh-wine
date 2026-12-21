#!/usr/bin/env bash
# Configure and build the Wine tree in build/obj (wow64: i386 + x86_64 PE, x86_64 unix),
# then install into build/dist. Uses ccache when it is on PATH.
source "$(dirname "$0")/lib.sh"

jobs="${JOBS:-$(sysctl -n hw.ncpu)}"
launcher=""
if command -v ccache >/dev/null 2>&1; then
    launcher="ccache "
fi

mkdir -p "$obj"
cd "$obj"
if [ ! -f Makefile ] || [ "${RECONFIGURE:-0}" = 1 ]; then
    log "configure"
    "$src/configure" \
        --prefix="$dist" \
        --enable-archs=i386,x86_64 \
        --disable-tests \
        --with-coreaudio \
        --with-freetype \
        --with-gnutls \
        --with-mingw \
        --with-opengl \
        --with-sdl \
        --with-vulkan \
        --without-alsa \
        --without-capi \
        --without-dbus \
        --without-gphoto \
        --without-gstreamer \
        --without-krb5 \
        --without-netapi \
        --without-oss \
        --without-pulse \
        --without-sane \
        --without-udev \
        --without-usb \
        --without-v4l2 \
        --without-wayland \
        --without-x \
        CC="${launcher}clang -arch x86_64" \
        CXX="${launcher}clang++ -arch x86_64" \
        x86_64_CC="${launcher}x86_64-w64-mingw32-gcc" \
        i386_CC="${launcher}i686-w64-mingw32-gcc"
fi

log "make -j$jobs"
make -j"$jobs"

log "install to $dist"
rm -rf "$dist"
make install >/dev/null
"$dist/bin/wine" --version
