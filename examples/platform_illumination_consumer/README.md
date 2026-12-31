# Reflector search, prescribed holds and resource replay

Run `tools/check_rust_consumers` from the repository root, or use
`tools/check_rust_consumers --git` to provision the committed libraries
from the local repository. The script builds a separate Cargo project and
runs it offline. No Elixir environment or external data files are needed.

The example supplies synthetic Earth-centred EME2000 anchors every 60 UTC
seconds from J2000 through 6,000 s. The prescribed circle has radius 7,000 km
and period 6,000 s. Cubic reconstruction interpolates between anchors.
The pole table has zero corrections, the Sun is fixed along inertial +X,
and the site is below the spacecraft at 1,500 s. This is a geometry test,
not a propagated environmental arc.

At the original sample epochs, cylindrical shadow covers ticks 32 through
68 and site elevation reaches five degrees on ticks 20 through 30. A separate
30 s search with a 1 s tracking lookback and 0.01 s tolerance finds one
window. Its edges before applying the half-second mission margins are
1,145.0637109375 s and 1,854.9362890625 s. The overhead check uses the
45° bisector and the equal-circle lens area for a displaced footprint.

A stationary +Z axis has constant Earth-limb clearance of about 24.3362°.
The scalar checker must review a missing cubic bracket. A prescribed body
wheel starting at 1 N m s gains 6 N m s from constant torque on the same
mesh. No simulated attitude or controller is involved.

The [rotating panel](src/generation.rs) uses the same source at interval
midpoints. A foreground plate partially covers a single cell. The first
sample checks the projected rectangle and the fixed-voltage diode current
independently. Rejection preserves the prefix and shadow duration. The
first half orbit has 32 shaded samples followed by eclipse. A back-facing
receiver also exercises the fixed grid clearance proof.

The [screened replay](src/screened.rs) compares a checkpoint restart with
three uninterrupted heater intervals. It checks circuit rejection before
screening, thermal rejection before committing the cell, and energy rejection
after screening without publishing tentative outside-limit time.

The [direct bus](src/bus.rs) holds each midpoint field through the transition
from constant current to voltage taper. A restart at 20 s reproduces the
uninterrupted battery state and shadow duration. A 50 W load then sheds
15 W and 14 W in order. An independent diode equation checks the remaining
21 W at both ends of each interval. A 100 W request leaves the prior
state intact. A later coverage failure discards a whole tentative batch.
