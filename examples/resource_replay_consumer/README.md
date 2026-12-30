# When does the spacecraft first exceed a limit?

This downstream simulation pairs a regulated array and converter battery
with an insulated two-node network and a recorder. It reports the first
affected component, epoch and signed margin, then continues to the end of
the history. The cases in [cases.txt](src/cases.txt) change illumination,
the operating band or required playback. These are synthetic planning
inputs, without operational authority.

## Reproduce

From the repository root with a host linker and Rust 1.91 or newer, run
`tools/check_rust_consumers` and `tools/check_rust_consumers --git`.
For this example alone, start at the repository root and choose
`source=path` or `source=git`. Git mode pins the committed revision and
provisions the local checkout once. Neither mode needs a registry or BEAM.

```sh
set -eu
source=path
root=$(pwd -P)
project=$(mktemp -d)
cp -R examples/resource_replay_consumer/. "$project/"
cd "$project"
cp Cargo.toml.in Cargo.toml
rev=$(git -C "$root" rev-parse HEAD)
for lib in electrothermal thermal power_loop power_balance battery_circuit solar timeline
do
  name=orbital_mission_analysis_$lib
  if [ "$source" = git ]; then
    echo "$name = { git = \"file://$root\", rev = \"$rev\" }"
  else
    echo "$name = { path = \"$root/crates/$name\" }"
  fi
done >> Cargo.toml
if [ "$source" = git ]; then
  GIT_ALLOW_PROTOCOL=file CARGO_NET_GIT_FETCH_WITH_CLI=true cargo fetch
else
  cargo generate-lockfile --offline
fi
cargo run --locked --offline
cargo test --locked --offline
```

## Experiment

The clock is elapsed TAI seconds from J2000. Ten contiguous half-open
10 s intervals cover [0, 100). All changes and samples lie on this grid.
In a synthetic body-centred inertial frame the midpoint spacecraft position
is (+2, 0, 0) km in sunlight or (−2, 0, 0) km in cylindrical shadow.
The body radius is 1 km and geocentric Sun direction is +X. These isolated
samples test lighting, with no implied motion between positions. The
supplied drive pose holds a +X body normal. Attitude is a body-to-inertial
Hamilton quaternion in wxyz order. No orbit, joint dynamics, structural
shading or drive power is inferred.

[Model inputs](src/model.rs) specify the string, channel, pack and node
properties. Wing and bus start at 298 and 280 K, respectively. The wing
represents the shared cell and array mounting plate. Its left-edge
temperature supplies both the string and the battery. The initially off
strip switches on at or below 298 K and off at or above 298.5 K. The shared
step adds held heater watts once to the 1 W mode demand, with 0.25 W phase
demand separate. The wing also receives 1 W of independent heat. Positive
current discharges. Interval cell heat includes irreversible dissipation
minus the signed current × kelvin × OCV temperature derivative term integrated
over time. Negative heat cools the node. The network receives joules divided
by duration in seconds after adding heaters. The bus is an insulated control.
This is an explicit sampled model. Adding sample edges can change the latch
history and the circuit integration.

The recorder starts with 8 bits, writes 3 bit/s and receives an assigned
8 bit/s offer on [0, 100), capped by a 2 bit/s transmitter. Required playback
takes exclusive ownership of the read port. It displaces ordinary service.
Subtract both actual delivery and ordinary downlink when balancing storage.
The example holds mode demand fixed across traffic cases and does not infer
radio power from a bit rate.

A negative margin advances state. Electrical offsets are added to the row
start once. SOC reserve is sampled at endpoints. Thermal and recorder
crossings already use the common clock. Margins describe the adverse row,
not the value at the crossing. Equal epochs prefer battery, thermal by node
ID, then recorder. The application retains the library order within each
node and the recorder's own priority. Recorder rows are staged independently.
A missing input stops before committing the affected row. Invalid traffic
rejects the submitted recorder segment. Retry on the original grid with the
same models and the saved prefix, including latch and event history.
