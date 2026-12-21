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
    # No nm check here: Xcode's nm cannot read the bitcode that rustc's newer LLVM embeds in
    # the std objects of the archive and then lists nothing. ld only pulls the members it
    # needs, and our own object has no undefined symbols, so the link is not affected.
    (cd "$root" && cargo build -q --release --locked -p kadeh-winemac --target "$rust_target")
}
