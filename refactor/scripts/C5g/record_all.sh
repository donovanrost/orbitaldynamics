#!/bin/sh
# Records the OLD validators' outcomes for the C5g artifacts (run BEFORE the old registry modules
# are deleted; execution_report needs the HEAD copies of its validator files restored, see node report).
cd "$(dirname "$0")/../../../packages/orbital_dynamics"
REV=${REV:-HEAD}
while IFS="	" read -r name spec reg; do
  [ -n "$ONLY" ] && [ "$ONLY" != "$name" ] && continue
  [ -z "$ONLY" ] && [ "$name" = execution_report ] && continue
  mod=$(git show $REV:packages/orbital_dynamics/lib/orbital_dynamics/contracts/$reg | grep -m1 -o 'defmodule [A-Za-z.]*' | cut -d' ' -f2)
  mix run ../../refactor/scripts/C2/record_snapshot.exs $name.v1 $spec $REV packages/orbital_dynamics/lib/orbital_dynamics/contracts/$reg $mod 2>&1 | tail -2
done < ../../refactor/scripts/C5g/specs.tsv
