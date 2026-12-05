#!/bin/sh
# Records every artifact in artifacts.tsv (old validator vs spec) and writes the snapshots.
# Run BEFORE the old validators are deleted. bases/<name>.exs, when present, supplies the
# base artifacts (producer-built or read from a checked-in file); RAW=1 keeps them in memory form.
cd "$(dirname "$0")/../../.."
root=$PWD
cut -f1 refactor/scripts/C5a/artifacts.tsv | while read -r name; do
  base="$root/refactor/scripts/C5a/bases/${name%.v1}.exs"
  if [ -f "$base" ]; then
    raw=0; [ "$name" = local_search_optimization_certificate.v1 ] && raw=1
    BASES_EXS="$base" RAW=$raw refactor/scripts/C5a/record.sh "$name" write 2>&1 | grep -v "^  \(differences\|BASE\)"
  else
    refactor/scripts/C5a/record.sh "$name" write 2>&1 | grep -v "^  \(differences\|BASE\)"
  fi
done
