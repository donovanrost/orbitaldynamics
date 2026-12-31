# Articulated solar-array replay

Run `tools/check_rust_consumers` from the repository root for path dependencies
or add `--git` for the pinned local revision. The script provisions the checkout
and then builds and runs [the example](src/main.rs) offline. It requires Rust
1.91 or later and a host linker.

The synthetic orbit has a 7,000 km radius, a 6,000 s period and a Sun fixed
150 million km away. Cubic reconstruction uses position and velocity anchors
every minute. The orientation table is synthetic. A 0.01 m² effective panel
receives 1,000 W/m² at normal incidence and delivers at most 8 W against a
10 W load. The battery starts at 20 Wh with unit efficiencies.

The joint initially moves away from the Sun. Check its braking point, a
two-axis winding, enclosure declines and a bound on the sunlit tail. Audit
the skipped intervals on the original mesh, including a mandatory edge at
95 s. Then extend through eclipse, raise the reserve to 18.5 Wh and locate the
first refused withdrawal. Restoring the original reserve and resuming at that
interval must reproduce the uninterrupted battery, joints and tracking totals.
The [ground caller](../../docs/rust.md#articulated-replay) separately checks
terminal energy and records its certificate.
