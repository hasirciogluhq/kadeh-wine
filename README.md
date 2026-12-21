# kadeh-wine

The Wine build used by [kadeh](https://github.com/hasirciogluhq/kadeh) on macOS: a vendor Wine source tree (LGPL)
with our changes, built for x86_64 macOS (wow64, runs under Rosetta 2 on Apple silicon).

## Layout

| Path | What |
| --- | --- |
| `wine/` | The Wine source tree. Edit it directly; our changes are normal commits on `main` |
| `crates/` | Rust code linked into Wine through a C ABI (`kadeh-winemac`: mouse motion helpers) |
| `scripts/` | `deps.sh`, `build.sh`, `package.sh`, `import-upstream.sh` |
| `upstream.toml` | The vendor source release `wine/` is based on |

## Branches

- `upstream` holds the vendor source unmodified, one commit per release.
- `main` merges `upstream` and adds our commits on top.
- New vendor release: `UPSTREAM_URL_TEMPLATE=… scripts/import-upstream.sh VERSION` commits it to `upstream`
  and merges it into the current branch; resolve conflicts, then commit.

## Build locally

Needs an x86_64 macOS host (or shell) with Xcode command line tools and pkg-config. `deps.sh` puts toolchains
and libraries into `build/deps` without Homebrew.

```sh
scripts/deps.sh
scripts/build.sh
build/dist/bin/wine --version
```

`build/obj` is kept between runs, so a rebuild after an edit is incremental.

## CI and releases

- `build.yml` runs on every push and PR on `macos-15-intel`: Rust tests and clippy, then the Wine build with ccache,
  a `wineboot` smoke test and an artifact. The dependency prefix and ccache are cached between runs.
- Releases use release-please with Conventional Commits. Merging the release PR tags `vX.Y.Z` and uploads
  `kadeh-wine-vX.Y.Z-x86_64-apple-darwin.tar.gz` and its `.sha256` to the release.

## License

LGPL-2.1-or-later, like Wine (see `LICENSE`).
