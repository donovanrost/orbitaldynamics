#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
pkg="$(cd "$here/../../.." && pwd)"
cache=${1:?Supply a local cache with jars/ and data/ matching the Orekit locks}
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/jars" "$work/data"
for pair in dependencies:jars data:data; do
  while read -r hash url file; do
    path="$work/${pair#*:}/$file"
    cp "$cache/${pair#*:}/$file" "$path"
    echo "$hash  $path" | shasum -a 256 -c -
  done < "$here/${pair%:*}.lock"
done
(cd "$pkg" && mix run dev/cdm_reference.exs "$work")
image=docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237
docker run --rm --pull=never --network none --platform linux/arm64 -w /work -v "$work:/work" -v "$here:/oracle:ro" "$image" sh -ec '
  javac -cp "jars/*" -d . /oracle/CdmReference.java /oracle/NdmReference.java
  for f in b1c2-*.kvn b1c2-*.xml p11-1.kvn p11-2.kvn p11-4.kvn alternate.kvn; do
    java -cp ".:jars/*" CdmReference "$f" > "$f.json"
  done
  java -cp ".:jars/*" NdmReference g12.xml g21.xml g22.xml mixed.xml legacy.xml > members'
diff -u - "$work/members" <<'EXPECTED'
g12.xml Apm Aem Acm
g21.xml Omm Omm Omm
g22.xml Opm Omm Oem Ocm
mixed.xml Cdm Oem Tdm Acm
legacy.xml Omm Cdm
EXPECTED
for result in "$work"/*.json; do
  name=$(basename "$result")
  case "$name" in
    alternate*) name=p11-3.kvn.json ;;
    *-4.*) name=b1c2-4.xml.json ;;
    *) name=${name/xml/kvn} ;;
  esac
  cmp "$result" "$here/../cdm/orekit/$name"
done
