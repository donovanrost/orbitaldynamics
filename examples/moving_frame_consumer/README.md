# Moving station

Run `tools/check_rust_consumers` from the repository root for local paths
or `tools/check_rust_consumers --git` for the full local HEAD revision.
The latter provisions a local Git checkout before offline builds. Both
include this [independent Cargo application](src/main.rs).

To run just this example from the repository root, use a clean commit
containing the libraries. For paths, leave `rev` empty. For pinned Git
set `rev=$(git rev-parse HEAD)` instead.

```sh
rev=''
app=$(mktemp -d)
cp -R examples/moving_frame_consumer/src "$app/"
cp examples/moving_frame_consumer/Cargo.toml.in "$app/Cargo.toml"
tools/cargo_consumer_deps "$rev" ardatz denbora neurri orbital_foundation_rotation >> "$app/Cargo.toml"
(
  cd "$app"
  if [ -n "$rev" ]; then
    GIT_ALLOW_PROTOCOL=file CARGO_NET_GIT_FETCH_WITH_CLI=true cargo fetch
  else
    cargo generate-lockfile --offline
  fi
  cargo run --locked --offline
)
```

The station drifts east at 1 m/s. A second point moves relative to the
station. The first edge adds station position and drift in terrestrial
axes. The second rotates into inertial axes using a synthetic
[Earth rotation angle](https://github.com/liberfa/erfa/blob/master/src/era00.c).
For increasing angle the target axes rotate relative to the source at
negative z rate. The velocity correction subtracts the cross product
of that rate with the rotated point before adding origin velocity.

At TT noon on 2000-01-01, assume UT1 equals UTC and TAI leads UTC by
32 seconds. Compare positions at offsets of ±1 and ±0.5 seconds with an
independent trigonometric trajectory. Richardson extrapolation of its
central differences checks velocity within 1e-10 km/s per component.
Position tolerance is 1e-9 km. Omitting the rate, reversing its sign or
dropping station drift must each fail the velocity check. These limits
describe this synthetic example only. The library neither resolves
civil time nor supplies Earth orientation data.
