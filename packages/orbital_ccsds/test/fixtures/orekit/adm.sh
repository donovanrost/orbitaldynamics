#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
pkg=$(cd "$here/../../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/jars" "$work/data"
for entry in dependencies:jars data:data; do
  while read -r hash url file; do
    path="$work/${entry#*:}/$file"
    curl -fsSL --retry 2 "$url" -o "$path"
    echo "$hash  $path" | shasum -a 256 -c -
  done < "$here/${entry%:*}.lock"
done
(cd "$pkg" && ADM_EXCHANGE="$work/encoded" mix run dev/adm_exchange.exs)
image=docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237
docker run --rm --platform linux/arm64 -w /work -v "$work:/work" -v "$here/..:/fixtures" "$image" sh -ec '
  javac -cp "jars/*" -d . /fixtures/orekit/AdmExchange.java
  for input in encoded/*; do
    name=${input#encoded/}
    java -cp ".:jars/*" AdmExchange "${name%%-*}" "$input" "/fixtures/adm/orekit/$name" "$name.json"
  done'
python3 - "$work" "$here/../adm/orekit/reference.json" <<'PY'
import json
import sys
from pathlib import Path
truth = {}
for source in sorted(Path(sys.argv[1]).glob("*.kvn.json")):
    value = json.loads(source.read_text())
    if value != json.loads(source.with_name(source.name.replace(".kvn.", ".xml.")).read_text()):
        raise ValueError(f"Encoded formats disagree for {source}")
    truth[source.name[:-len(".kvn.json")]] = value
Path(sys.argv[2]).write_text(json.dumps(truth, indent=2) + "\n")
PY
