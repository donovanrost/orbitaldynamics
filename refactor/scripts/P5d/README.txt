Regenerate (from the worktree root, S = any scratch dir):
  elixir refactor/scripts/G1/graph_dump.exs packages/orbital_campaign_evidence/lib > $S/ev.tsv
  for each consumer package n and dir k in lib,test:
    elixir refactor/scripts/G1/graph_dump.exs packages/$n/$k packages/orbital_campaign_evidence/lib \
      | awk -F'\t' -v n=$n -v k=$k '$1=="E" && $3 ~ /^LIB:/ && $2 !~ /^LIB:/ {print n"\t"k"\t"$2"\t"$3"\t"$5}' >> $S/ext.tsv
  python3 -I refactor/scripts/P5d/build_map.py $S/ev.tsv $S/ext.tsv refactor/analysis
  python3 -I refactor/scripts/P5d/check_map.py $S/ev.tsv $S/ext.tsv refactor/analysis/P5d_module_map.exs refactor/analysis/P5d_check.txt
  python3 -I refactor/scripts/P5d/dup_estimate.py packages/orbital_campaign_evidence/lib
(refactor/analysis/P5d_external_edges.tsv is a committed copy of ext.tsv; lift_analysis.py is the exploratory
first pass that found the replanning-only set.)
