#!/bin/sh
# Run from the crate directory. Each invocation owns its output directory.
set -eu
out=${1:?supply an unused output directory}
mkdir "$out"
cargo build --release --locked
run() {
  panel=$1
  name=$2
  shift 2
  target/release/wave_optics "$panel" "$@" >"$out/$panel-$name.csv"
}

for panel in 30 90; do
  run "$panel" base 256 0.008 1536 6 818 12 taper,raw
  run "$panel" fine 512 0.004 192 6 818 12 taper,raw
  run "$panel" wide 512 0.008 192 6 921 12 taper,raw
done
for panel in 10 strong; do
  run "$panel" base 512 0.004 1536 6 818 12 taper,raw
  run "$panel" coarse 256 0.008 384 6 818 12 taper,raw
  run "$panel" fine 1024 0.002 64 5 818 12 taper,raw
  run "$panel" wide 1024 0.004 96 5 921 12 taper,raw
done
run strong wide8 512 0.008 128 6 921 12 taper,raw
run strong crop 512 0.004 96 5 921 12 taper,crop,raw
run 10 wide8 512 0.008 192 6 921 12 taper,raw
run 10 crop8 256 0.008 192 6 921 12 taper,crop,raw
for panel in 10 30 90 strong; do
  if [ "$panel" = strong ] || [ "$panel" = 10 ]; then
    n=512; dx=0.004; draws=128; forward=64
  else
    n=256; dx=0.008; draws=384; forward=128
  fi
  run "$panel" round   "$n" "$dx" "$draws" 6 818 12 taper,round,raw
  run "$panel" none    "$n" "$dx" "$draws" 6 818  0 taper,fixed,raw
  run "$panel" legacy  "$n" "$dx" "$draws" 6 818  3 taper,legacy,raw
  run "$panel" deep    "$n" "$dx" 128 6 818 16 taper,raw
  run "$panel" seam    "$n" "$dx" 128 6 818 12 base,raw
  run "$panel" forward "$n" "$dx" "$forward" 6 818 12 taper,forward,raw
  case "$panel" in
    10) run 10 lattice 1024 0.008 64 5 922 12 taper,fixed,raw
        run 10 pixel 1536 0.0144 64 4 923 12 taper,fixed,raw
        run 10 large 1024 0.008 96 5 924 12 taper,raw ;;
    90) run 90 lattice 384 0.0101 128 5 922 12 taper,fixed,raw ;;
    *) run "$panel" lattice 768 0.0101 96 5 922 12 taper,fixed,raw ;;
  esac
done
python3 compare.py "$out" >"$out/comparison.csv"
