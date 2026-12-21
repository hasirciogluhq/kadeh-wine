#!/usr/bin/env bash
# Import a new vendor source release onto the `upstream` branch, then merge it into the
# current branch. Usage: import-upstream.sh VERSION
# The tarball URL comes from UPSTREAM_URL_TEMPLATE ({version} is replaced).
source "$(dirname "$0")/lib.sh"

version="${1:?usage: import-upstream.sh VERSION}"
template="${UPSTREAM_URL_TEMPLATE:?set UPSTREAM_URL_TEMPLATE to the source tarball URL ({version} is replaced)}"
url="${template//\{version\}/$version}"
tarball="$cache/sources-$version.tar.gz"

cd "$root"
if [ -n "$(git status --porcelain)" ]; then
    log "working tree is not clean"
    exit 1
fi
branch="$(git rev-parse --abbrev-ref HEAD)"

mkdir -p "$cache"
if [ ! -f "$tarball" ]; then
    log "downloading $version"
    curl -fsSL --retry 3 -o "$tarball.part" "$url"
    mv "$tarball.part" "$tarball"
fi
sha="$(shasum -a 256 "$tarball" | cut -d' ' -f1)"

git checkout -q upstream
git rm -rq --ignore-unmatch wine
rm -rf wine
mkdir wine
tar -xzf "$tarball" -C wine --strip-components 2 sources/wine
git add -A wine
git commit -q -m "upstream: import vendor Wine source $version ($(cat wine/VERSION))"
git checkout -q "$branch"

sed -i '' -e "s/^version = .*/version = \"$version\"/" -e "s/^sha256 = .*/sha256 = \"$sha\"/" \
    -e "s/^wine = .*/wine = \"$(git show upstream:wine/VERSION | sed 's/Wine version //')\"/" upstream.toml
git merge --no-ff --no-commit upstream || true
git add upstream.toml
log "merged upstream $version into $branch; resolve conflicts if any, then commit"
