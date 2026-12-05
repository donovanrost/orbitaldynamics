#!/bin/sh
# Clone deps/ and _build/ from an existing checkout into this worktree (APFS copy-on-write),
# so a fresh node worktree needs neither network nor a cold compile.
#   usage: refactor/scripts/bootstrap_worktree.sh <source_repo_root>
set -e
SRC=${1:?source repo root required}
DST=$(git rev-parse --show-toplevel)
[ "$SRC" = "$DST" ] && { echo "source == destination"; exit 1; }
for d in . packages/* apps/* tools/*; do
  [ -d "$DST/$d" ] || continue
  for sub in deps _build; do
    if [ -d "$SRC/$d/$sub" ] && [ ! -e "$DST/$d/$sub" ]; then
      cp -c -R "$SRC/$d/$sub" "$DST/$d/$sub" 2>/dev/null || cp -R "$SRC/$d/$sub" "$DST/$d/$sub"
      echo "cloned $d/$sub"
    fi
  done
done
echo "bootstrap done. New packages without deps/: run 'mix deps.get' (HEX_OFFLINE=1 if offline)."
