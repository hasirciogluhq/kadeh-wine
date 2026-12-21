# kadeh-wine

The Wine build used by [kadeh](https://github.com/hasirciogluhq/kadeh) on macOS: a pinned upstream Wine source tree,
our patches on top, built for x86_64 macOS (wow64, runs under Rosetta 2 on Apple silicon).

## Layout

| Path | What |
| --- | --- |
| `upstream.toml` | Pinned upstream source version and sha256 |
| `patches/` | Our patches to the Wine tree, applied in name order |
| `crates/` | Rust code linked into Wine through a C ABI (`kadeh-winemac`: mouse motion helpers) |
| `scripts/` | `deps.sh`, `fetch.sh`, `patch.sh`, `build.sh`, `package.sh` |

## Build locally

Needs an x86_64 Homebrew (`/usr/local`) on macOS.

```sh
scripts/deps.sh
export UPSTREAM_URL_TEMPLATE='https://…/sources-{version}.tar.gz'
scripts/fetch.sh && scripts/patch.sh && scripts/build.sh
build/dist/bin/wine --version
```

`build/obj` is kept between runs, so a rebuild after a patch change is incremental.

## CI and releases

- `build.yml` runs on every push and PR on `macos-15-intel`: Rust tests and clippy, then the Wine build with ccache,
  a `wineboot` smoke test and an artifact. ccache, the upstream tarball and Homebrew downloads are cached.
- The tarball URL comes from the `UPSTREAM_URL_TEMPLATE` repository variable.
- Releases use release-please with Conventional Commits. Merging the release PR tags `vX.Y.Z` and uploads
  `kadeh-wine-vX.Y.Z-x86_64-apple-darwin.tar.gz` and its `.sha256` to the release.

## License

LGPL-2.1-or-later, like Wine (see `LICENSE`).
