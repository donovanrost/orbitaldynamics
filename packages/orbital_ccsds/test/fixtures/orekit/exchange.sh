set -eu
javac -cp 'jars/*' -d . /fixtures/orekit/Exchange.java
if [ "$1" = generate ]; then
for pair in 'opm g02' 'omm g09' 'oem g11' 'oem g12' 'oem g13' 'opm g04' 'oem physical'; do
  set -- $pair
  src=/fixtures/$2.kvn
  [ "$2" != physical ] || src=/work/physical.kvn
  for f in kvn xml; do
    base=/fixtures/orekit/generated/$2
    java -cp '.:jars/*' Exchange "$1" "$src" "$base.$f" "$base.json"
  done
done
# Orekit outputs decimal KVN Doppler counts. Exercise this keyword in XML.
sed '/^DOPPLER_COUNT = /d' /fixtures/tdm/exchange.kvn > /work/tdm.kvn
for f in kvn xml; do
  src=/fixtures/tdm/exchange.kvn
  [ "$f" != kvn ] || src=/work/tdm.kvn
  base=/fixtures/orekit/generated/tdm.$f
  java -cp '.:jars/*' Exchange tdm "$src" "$base" "$base.json"
done
for f in kvn xml; do
  base=/fixtures/orekit/generated/ocm.$f
  java -cp ".:jars/*" Exchange ocm /fixtures/ocm/exchange.kvn "$base" "$base.json"
done
exit 0
fi
for pair in 'ocm ocm' 'opm g02' 'omm g09' 'oem g13' 'tdm tdm' 'tdm tdm1'; do
  set -- $pair
  for f in kvn xml; do
    base=/fixtures/orekit/encoded/$2
    java -cp '.:jars/*' Exchange "$1" "$base.$f" /work/reparsed.kvn "$base.$f.json"
  done
done
