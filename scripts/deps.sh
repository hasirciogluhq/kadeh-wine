#!/usr/bin/env bash
# Install the build dependencies with Homebrew (x86_64 macOS).
set -euo pipefail

brew install --quiet \
    bison \
    ccache \
    flex \
    freetype \
    gettext \
    gnutls \
    mingw-w64 \
    molten-vk \
    pkgconf \
    sdl2
