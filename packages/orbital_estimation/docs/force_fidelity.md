# Force fidelity for synchronous nadir guidance

## Registration before scoring

Keep the [receiver study](receiver_envelope.md) unchanged as the comparison.
Use its four independent padded full-force arcs, ground loader, nominal
zero EOP and second grid 0…1800 inclusive. Only synthesis and evaluation
see truth. Supply the research navigator with normalized coefficients from
the same [degree 20 field](https://doi.org/10.5880/ICGEM.2019.003)
(Brockmann, Schubert, Mayer-Gürr and Schuh, 2019, CC BY 4.0), GM, radius,
epoch and initial rotation. Advance the frozen celestial factor with Earth
rotation per [IERS chapter 5](https://iers-conventions.obspm.fr/content/chapter5/icc5.pdf).
Measure the maximum rotation difference every second through 1800 s.
No extrapolation claim. Keep the baseline observation and ground behavior.

At identical PV telescope signed changes from inertial J₂ (K0) through
field constants at fixed pole, rotated C₂₀ (K1), all zonals through 20,
all orders through 20, Sun, Moon, drag and radiation pressure. Check
closure to direct ground total and independent normalized recurrence
against the ground kernel with identical axes to 1e−14 km/s² vector
error. Compare centred five-point acceleration derivatives at strides
one and two, including rotation of both input and output in an analytic
gravity check. Require stencil agreement and closure against differentiated
velocities within .01 µdeg/s and .001 µdeg/s². Report vector and RTN
errors, normal acceleration divided by transverse speed, axes errors
and first crossings. Compare truncations separately against 20×20.

Price K0, K1, zonals through 3, 4, 6 (K2), and square fields through
2, 3, 4, 6, 8, 12, 16, 20 (K3). Require worst identical-PV residuals
≤ .20 µdeg/s and .01 µdeg/s² on every arc. Stop for review if any
individual environmental term exceeds .05 µdeg/s. At each commit fit
a quadratic to field minus K0 along its uncorrected K0 prediction at
0, 30, 60 s. Apply at every RK stage and differentiate at query time.
Keep the K0 gravity gradient for covariance. Test transport from truth
at each minute at seconds 0…60 including both sides of joins, alongside
ideal-field propagation. Require ≤500 µdeg, .25 µdeg/s and .01 µdeg/s².
Only if an identical-PV pass fails transport try cubic at 0,20,40,60.
Require identical predicted PV bits and missing or rejected join changes
≤.01 µdeg/s and .001 µdeg/s². Stop for review on discontinuity.

Use three paired alternating release runs on M1 Pro with copy baseline,
at least nine warm batches, median mixed query (0…59 s) ≤200 ns, report
0 and 60 separately. Require predict/correct including refresh ≤10/20 µs,
K0 regression ≤5%, no allocations, persistent/scratch ≤1024/4096 B,
stack ≤2 KiB, closed abort/LTO link without reachable panic and ≤32 KiB
including immutable tables. Rank passes by mixed query plus correct/60,
then smaller field. If none pass, diagnose the cheapest accuracy pass
or minimize max(rate/.20, angular acceleration/.01) at identical PV.

Repeat the receiver study's 16 mandatory points across A–D for W/O/G
and diagnostic G*, same seeds, E/L/D, challenges, both long windows,
expiry, consistency and unchanged matched controls. Repeat the earlier
Taylor J₂ synchronous experiment only as a baseline regression. Require
all receiver gates including ≤2 failures per thousand, Wilson lower
availability ≥.95, age-300 RMS and consistency for one non-diagnostic
filter across all points plus force and resource gates before a separate
host experiment. Report smaller passing subsets. Require exact replay
within a build and discrete agreement on identical prepared inputs in
Linux x86-64, continuous summary tolerance 1e−9 absolute plus 1e−10
relative. No ground rollout or closed-loop admission.
