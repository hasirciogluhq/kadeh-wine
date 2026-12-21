# Builds the Rust static libraries that Wine's unix side links. Sourced after lib.sh.
# Kept out of lib.sh so that changing it does not invalidate the CI deps cache.

rust_target=x86_64-apple-darwin
rust_lib_dir="$root/target/$rust_target/release"

# build_rust: build the libraries into $rust_lib_dir. Wine links them with -l (see
# dlls/winemac.drv/Makefile.in); build.sh puts -L$rust_lib_dir in configure's LDFLAGS.
build_rust() {
    command -v cargo >/dev/null || { log "cargo not found; install Rust (rustup)"; return 1; }
    if command -v rustup >/dev/null && ! rustup target list --installed | grep -qx "$rust_target"; then
        rustup target add "$rust_target"
    fi
    log "cargo build ($rust_target)"
    (cd "$root" && cargo build -q --release --locked -p kadeh-winemac --target "$rust_target")
    # Fail here, not at the winemac.so link, when the archive lacks the C entry points.
    # nm exits non-zero on the std objects' embedded bitcode, so its status is ignored.
    local syms
    syms="$(nm -g "$rust_lib_dir/libkadeh_winemac.a" 2>/dev/null || true)"
    if ! grep -q ' T _kadeh_mouse_accum_push$' <<<"$syms"; then
        log "libkadeh_winemac.a has no _kadeh_mouse_accum_push ($(rustc --version))"
        return 1
    fi
}
