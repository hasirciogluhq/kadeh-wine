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

# Tools from scripts/deps.sh come first.
PATH="$deps/bin:$deps/llvm-mingw/bin:$PATH"
export PATH
