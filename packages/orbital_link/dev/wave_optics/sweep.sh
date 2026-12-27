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

for panel in 10 30 90 strong; do
  run "$panel" base    256 0.008 1536 6 818 12 base,raw
  run "$panel" round   256 0.008  512 6 818 12 round,raw
  run "$panel" none    256 0.008  512 6 818  0 fixed,raw
  run "$panel" legacy  256 0.008  512 6 818  3 legacy,raw
  run "$panel" deep    256 0.008  256 6 818 16 base,raw
  run "$panel" forward 256 0.008  256 6 818 12 forward,raw
  run "$panel" fine    512 0.004  384 6 818 12 base,raw
  run "$panel" wide    512 0.008  384 6 818 12 base,raw
  run "$panel" guard   256 0.008  512 6 818 12 taper,raw
  case "$panel" in
    10) run 10 lattice 1024 0.008 128 5 818 12 fixed,raw
        run 10 pixel 1536 0.0144 64 4 818 12 fixed,raw
        run 10 large   1024 0.008 192 5 818 12 base,raw ;;
    90) run 90 lattice 384 0.0101 128 5 818 12 fixed,raw ;;
    *) run "$panel" lattice 768 0.0101 128 5 818 12 fixed,raw ;;
  esac
done
python3 compare.py "$out" >"$out/comparison.csv"
