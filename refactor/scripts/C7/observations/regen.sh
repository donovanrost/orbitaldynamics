#!/bin/sh
# regenerate observation declarations + ops helpers from the pre-change extractors in scratch/orig
set -e
S=/private/tmp/claude-501/scratch
W=/Users/donovanrost/projects/ex-orbital-dynamics/.claude/worktrees/decomp-C7/packages/orbital_evidence
rm -rf $S/obs
(cd $S/orig/packages/orbital_dynamics && elixir $S/gen.exs $S/obs $S/extra_keys.json 2>&1 | grep -v "warning:\|│\|└\|^$\|~" | head -5 | cut -c1-200)
elixir $S/helpers_gen.exs $S/helpers_out.ex 2>&1 | grep -v "warning:\|│\|└\|^$\|~" | tail -2
python3 -c "
s=open('$S/helpers_out.ex').read().replace('  |> Enum.map(&stringify_keys/1)\n','')
open('$S/helpers_out.ex','w').write(s)"
(cd $S && elixir assemble_ops.exs)
rm -f $W/priv/observations/*.json
cp $S/obs/*.v*.json $S/obs/_pressure_rules.json $W/priv/observations/
(cd $W && mix format)
