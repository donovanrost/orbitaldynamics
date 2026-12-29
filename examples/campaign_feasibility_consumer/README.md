# Battery and downlink eligibility before ranking

Run `tools/check_rust_consumers` from the repository root or add `--git`
for a local checkout at committed HEAD. The script supplies paths or pinned
revisions for `orbital_campaign_feasibility`, `orbital_resources_energy`
and `orbital_optimization_ranking` and checks the resulting dependency tree.

This example starts at the resource boundary. The following reference
scenario fixes the meaning of the alternatives for an upstream caller.
At 2026-01-01 00:00:00 UTC, spacecraft `sc_1` has inertial position
(6878, 0, 0) km and velocity (0, 7.6, 0) km/s. Use J2 = 0.00108263,
equatorial radius 6378.137 km and GM 398600.4418 km³/s². For this
illustration fixed and inertial axes coincide at the origin of time.
Rotate inertial vectors about Z by −7.292115e−5 rad/s times elapsed seconds
to obtain fixed vectors. The fixed equatorial target and station are at
east longitudes 5° and 20°, altitude zero. Sightlines point from spacecraft
to surface. Body X is along track, Z nadir, with right-handed active roll
about X, a +Z instrument and a 30° roll limit.

The example takes declared engineering inputs. It does not propagate or
compute access, pointing or radio closure. The mutually exclusive early,
middle and late collections finish at 60, 90 and 120 seconds respectively,
consume 60, 20 and 10 Wh and have objective scores 10, 9 and 9. Each starts
at 80 Wh of 100 Wh. A 50 Wh recharge ends at 240 seconds. A fixed 2.2 GHz
downlink supplies 500000 net bit/s for 120 seconds of service, [270,390).
That is 7.5 decimal MB of potential capacity against 10 MB required. No
allocation or delivery is inferred. A real caller can pass integrated pass
bits directly or use `Capacity::SupportedVolumeMb` for a point budget.

The battery minimum includes both sides of every activity. Map
`Position::After(0)` to that option's collection end. At minimum SOC 0.5,
the highest score fails by 0.3 and generation order breaks the remaining
tie. Raising only the floor to 0.75 excludes all three. The completion
fraction threshold is inclusive at 0.75 in both runs. See the
[ground contract](../../docs/rust.md#campaign-feasibility) for limits.
