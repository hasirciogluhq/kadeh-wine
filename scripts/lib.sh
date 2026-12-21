# Shared helpers, sourced by the other scripts.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$root/wine"
obj="$root/build/obj"
dist="$root/build/dist"
deps="${KW_DEPS:-$root/build/deps}"
cache="${KW_CACHE:-$root/.cache}"

# toml_get KEY: a string value from upstream.toml.
toml_get() {
    sed -n "s/^$1 *= *\"\(.*\)\"/\1/p" "$root/upstream.toml"
}

log() {
    printf '==> %s\n' "$*" >&2
}

# The unix side is always x86_64. Apple silicon cross-compiles natively (no Rosetta for the
# compilers); an Intel host builds natively.
host_cc="/usr/bin/clang -arch x86_64"
host_cxx="/usr/bin/clang++ -arch x86_64"
if [ "$(uname -m)" = arm64 ]; then
    cross=1
    host_args=(--host=x86_64-apple-darwin)
    # A developer machine stays usable during a build; JOBS overrides.
    jobs="${JOBS:-4}"
else
    cross=0
    host_args=()
    jobs="${JOBS:-$(sysctl -n hw.ncpu)}"
fi

# Tools from scripts/deps.sh come first.
PATH="$deps/bin:$deps/llvm-mingw/bin:$PATH"
export PATH
