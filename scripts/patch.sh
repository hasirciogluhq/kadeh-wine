#!/usr/bin/env bash
# Apply patches/*.patch to build/src in name order. Any failing hunk stops the build.
source "$(dirname "$0")/lib.sh"

shopt -s nullglob
patches=("$root"/patches/*.patch)
if [ ${#patches[@]} -eq 0 ]; then
    log "no patches"
    exit 0
fi
for p in "${patches[@]}"; do
    log "applying $(basename "$p")"
    patch -d "$src" -p1 --forward --batch --no-backup-if-mismatch <"$p"
done
