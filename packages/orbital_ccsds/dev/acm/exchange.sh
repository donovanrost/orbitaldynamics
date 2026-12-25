#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
cache=${1:?Supply a local directory with jars/ and data/ matching the Orekit locks}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/jars" "$work/data"
for entry in dependencies:jars data:data; do
  while read -r hash url file; do
    dest="${entry#*:}/$file"
    cp "$cache/$dest" "$work/$dest"
    echo "$hash  $work/$dest" | shasum -a 256 -c - >/dev/null
  done < "test/fixtures/orekit/${entry%:*}.lock"
done
mix run dev/acm/encode.exs "$work"
# Orekit uses SENSOR for the XML element named sensorData in SANA 4.0.0.
sed -e "s/sensorData/SENSOR/g" "$work/input.xml" >"$work/orekit.xml"
mv "$work/orekit.xml" "$work/input.xml"
cp test/fixtures/orekit/AdmExchange.java dev/acm/AcmExchange.java "$work"
image=docker.io/library/maven@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237
docker run --rm --pull=never --network none --platform linux/arm64 -w /work -v "$work:/work" "$image" sh -ec '
  javac -cp "jars/*" *.java
  java -cp ".:jars/*" AcmExchange'
cmp "$work/kvn.json" "$work/xml.json"
dest=test/fixtures/adm/orekit
python3 -m json.tool "$work/kvn.json" "$dest/acm.json"
cp "$work"/acm.{kvn,xml} "$dest/"
