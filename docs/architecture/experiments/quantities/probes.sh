#!/bin/sh
# Run after a release build in the temporary Cargo project.
set -eu
[ -f target/release/quantity-study ] && [ ! -e ../src/bin/probe.rs ] || exit 1
mkdir -p ../src/bin
trap 'rm -f ../src/bin/probe.rs' EXIT
probe() {
    expected=$1
    shift
    echo "fn main() { $* }" >../src/bin/probe.rs
    if cargo "+$version" build --release --offline --locked --bin probe 2>error; then
        actual=pass
    else
        # Unresolved imports and toolchain failures must never count as type errors.
        grep -q '^error\[E0308\]' error || { cat error; exit 1; }
        if grep '^error\[' error | grep -v '^error\[E0308\]'; then cat error; exit 1; fi
        actual=reject
    fi
    echo "$actual  $*"
    [ "$expected" = "$actual" ] || { cat error; exit 1; }
}
# Compile the receiving function with a correct input, then change only the argument.
pair() {
    prefix="$1 fn accept(_: $2) {}"
    probe pass "$prefix accept($3);"
    probe "$5" "$prefix accept($4);"
}
n='use quantity_study::*;'
pair "$n" ProducedMb 'ProducedMb::from_mb(1.).unwrap()' 'OfferedMb::from_mb(1.).unwrap()' reject
pair "$n" ProducedMb 'ProducedMb::from_mb(1.).unwrap()' 'DeltaWh::from_wh(1.).unwrap()' reject
pair "$n" EnergyJ 'EnergyJ(1.)' 'TorqueNm(1.)' reject
pair "$n" AbsoluteK 'AbsoluteK(280.)' 'DifferenceK(5.)' reject
pair "$n" Radians 'Radians(1.)' 'Hertz(1.)' reject
pair "$n" GradientPerS2 'GradientPerS2(1.)' 'AccelerationMPerS2(1.)' reject

u='use uom::si::f64::*;'
pair "$u" Energy 'Energy::default()' 'Torque::default()' reject
pair "$u" ThermodynamicTemperature 'ThermodynamicTemperature::default()' 'TemperatureInterval::default()' reject
pair "$u" Angle 'Angle::default()' 'Frequency::default()' reject
pair "$u" Information 'Information::default()' 'Energy::default()' reject
pair "$u type Offered = Information; type Produced = Information;" Produced 'Produced::default()' 'Offered::default()' pass

q='use quantity::*;'
pair "$q" Energy JOULE 'NEWTON * METER' pass
pair "$q" Temperature KELVIN '2. * KELVIN - KELVIN' pass
pair "$q" Angle RADIANS HERTZ reject
pair "$q" Energy JOULE METER reject
pair "$q" 'Quantity<f64, SIUnit<-2,0,0,0,0,0,0>>' 'HERTZ * HERTZ' 'METER / SECOND / SECOND' reject
