# Builds the Rust static libraries that Wine's unix side links. Sourced after lib.sh.
# Kept out of lib.sh so that changing it does not invalidate the CI deps cache.

rust_target=x86_64-apple-darwin
winemac_lib="$root/target/$rust_target/release/libkadeh_winemac.a"

# build_rust: build the libraries and set rust_make_args, the make variables that point
# Wine's makefiles at them (dlls/winemac.drv/Makefile.in uses KADEH_WINEMAC_LIB).
build_rust() {
    command -v cargo >/dev/null || { log "cargo not found; install Rust (rustup)"; return 1; }
    if command -v rustup >/dev/null && ! rustup target list --installed | grep -qx "$rust_target"; then
        rustup target add "$rust_target"
    fi
    log "cargo build ($rust_target)"
    (cd "$root" && cargo build -q --release --locked -p kadeh-winemac --target "$rust_target")
    rust_make_args=("KADEH_WINEMAC_LIB=$winemac_lib")
}
