# Patches

- Patches apply to the Wine tree with `patch -p1`, in name order: `0001-short-name.patch`, `0002-...`.
- A patch SHOULD only add thin C hooks; logic lives in Rust crates under `crates/` and is reached through their C header.
- Each patch MUST start with a short header saying what it changes and why.
- On an upstream bump every patch MUST apply without fuzz; rebase the failing ones.
