# Fixed solar array replay

Run `tools/check_rust_consumers` from the repository root. The script creates
a separate Cargo project, supplies the library paths and runs the example
offline. Use `--git` for the committed revision via a local Git checkout.
For a standalone project, copy [main.rs](src/main.rs) and depend on
`orbital_mission_analysis_solar` as in the [Rust guide](../../docs/rust.md#solar-generation).
No ephemeris files or ground runtime are required.

The example uses synthetic midpoint positions in kilometres relative to
a 1 km sphere. The Sun is a 1 km sphere at (100, 0, 0) km. Five one-second
intervals start at elapsed TAI second zero. These samples test geometry
and power in isolation. They do not describe a propagated orbit. With
1000 W/m² fixed flux, 2 m² physical area, 0.5 m² effective area and 80%
conversion, normal incidence gives exactly 400 W. The first and last
positions coincide, but the final half-turn puts the panel on its back.
The two partial eclipses use circular segment overlap in the angular plane.
The reference uses two sectors minus the two triangles computed with
Heron’s formula. The panel cosine is 102 / √(102² + 1.02²) because the
spacecraft sees the Sun slightly off axis.

The second case uses a point Sun and a 301 K supplied node. Compare a
16-cell string at 28 V with two series groups of eight, one receiving 18%
of incident light, tracked over 0–80 V. The common current flows through
both groups until the weaker group bypasses. Both cases supply 0.08 Ω for the harness in
`StringConfig` and 0.08 Ω per cell in `CellReference`. The library folds
cell resistance into the single group and keeps it separate for the two
bypass groups. Replace `Temperature::Node(0)` with
`Temperature::Fixed { kelvin: 301.0 }` for a constant operating point
and omit the example's missing-node check. Voltages include a 0.35 V blocking drop and
a 0.5 V bypass clamp. These illustrative parameters match the independent
[terminal-equation tests](../../packages/orbital_mission_analysis/test/orbital/mission_analysis/resource/electrical_test.exs).
