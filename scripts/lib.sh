# Shared helpers, sourced by the other scripts.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$root/build/src"
obj="$root/build/obj"
dist="$root/build/dist"
cache="${KW_CACHE:-$root/.cache}"

# toml_get KEY: a string value from upstream.toml.
toml_get() {
    sed -n "s/^$1 *= *\"\(.*\)\"/\1/p" "$root/upstream.toml"
}

log() {
    printf '==> %s\n' "$*" >&2
}

# Homebrew bison and flex: the macOS ones are too old for Wine.
for tool in bison flex; do
    if command -v brew >/dev/null 2>&1 && [ -d "$(brew --prefix "$tool" 2>/dev/null)/bin" ]; then
        PATH="$(brew --prefix "$tool")/bin:$PATH"
    fi
done
export PATH
