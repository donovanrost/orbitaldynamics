# Orbital lifetime

`Orbital.Lifetime` predicts mean perigee crossing times for Earth LEO and tests a disposal
deadline. Runs are offline and deterministic for a given model, backend and weather series.
For a phase-resolved interface crossing and uncertainty window, see [Reentry](#reentry).
These design screens do not establish compliance or predict impact or survival.

## Example

Run in `iex -S mix` from this package. The following orbit starts on 1 January 2027 UTC.

```elixir
input = %{
  "epoch_s" => 852033600,
  "orbit" => %{"perigee_km" => 650, "apogee_km" => 650, "inclination_deg" => 51.6,
               "raan_deg" => 23, "argument_of_perigee_deg" => 40},
  "mass_kg" => 100, "area_m2" => 1, "drag_coefficient" => 2.2
}

forecast = Orbital.Lifetime.predict!(Map.put(input, "horizon_years", 25))
forecast["cases"]["nominal"]["status"]
assessment = Orbital.Lifetime.disposal!(Map.put(input, "max_years", "25_year"))
assessment["remedies"]
```

The example misses the nominal deadline. A burn near 23.23 m/s or total projected area
near 1.99 m² at Cd 2.2 meets it in this model. The searches are independent.

- Epochs count UTC calendar seconds from J2000 noon, from 2017-01-01 through
  3155716700 s. Years mean 365.25 days. The last known UTC offset continues into the future.
  Only the Sun direction repeats 100 Julian years earlier past 3155716700 s, near the end
  of the [analytic Sun](../orbital_astro/lib/orbital/astro/environment/analytic_sun.ex)
  interval. Weather, season and Earth rotation still use the forecast epoch.
- Supply mean elements as above or replace the orbit with `position_km` and `velocity_km_s`
  three-element arrays in Earth J2000. Altitudes are radii minus the Earth equatorial radius.
  Inclination must be 0.1°–179.9°, apogee at most 2000 km and perigee above
  `reentry_km` (120 by default, range 120–250). The Cartesian conversion first screens
  for a bound, inclined orbit above Earth with osculating apogee below 2100 km.
- Use fixed end-of-mission mass and representative projected area. Accepted area/mass is
  1e-9 to 0.05 m²/kg, Cd 0.1–5. Use ordinary compact spacecraft away from resonances.
  Attitude changes, sails, winds, J3 and higher harmonics, third bodies and radiation pressure
  are excluded. The area bound alone cannot guarantee those effects are small.
- `predict!` returns `orbit_lifetime.v1`. The horizon defaults to 100 years. `disposal!`
  returns `disposal_assessment.v1` and stops at the requirement. Specify `max_years` as
  a number or `"5_year"` or `"25_year"`. Both duration inputs accept 1e-8 to 100 years.
  The time presets reflect [FCC 22-74](https://docs.fcc.gov/public/attachments/FCC-22-74A1.pdf)
  and [IADC guidelines §5.3.2](https://www.unoosa.org/res/oosadoc/data/documents/2025/aac_105c_12025crp/aac_105c_12025crp_9_0_html/AC105_C1_2025_CRP09E.pdf).
  They omit applicability, reliability, collision risk and other requirements.
- Reports echo input and model settings. Each case includes weather identity, elapsed sample
  times, unwrapped node, mean elements, steps and density evaluations. A `reentered` case
  gives lifetime and crossing epoch. A `censored` case gives a lower bound, with null
  lifetime, epoch and disposal margin. A crossing exactly at the deadline passes.
  The first sample of predicted semimajor-axis loss above 1 km per revolution is recorded
  in `first_breakdown`. The remaining averaged descent is a terminal estimate. No along-track
  phase is retained.
- `governing` defaults to `"nominal"`. Choose another case by name or `"all"` to require
  every case to pass. On failure, the report brackets the minimum tangential retrograde
  impulse at mean apogee (vis-viva, fixed mass, no coast) and the minimum total physical
  projected area (`area_m2`) at fixed mass and Cd. On a circle the descending node becomes apogee.
  Bisection ends within 0.01 m/s or 1e-5 m²/kg times mass respectively. Integration tests independently
  propagate the reported bracket endpoints. Minimality assumes local monotonicity. Changing J2 geometry and
  weather can defeat global monotonicity. The burn limit puts perigee at the threshold,
  counted as an immediate crossing. Area is limited to 0.05 m²/kg times mass. An
  `infeasible` result means the upper bound failed.

## Weather sources

Default low, nominal and high are the paired 5th, 50th and 95th percentile F10.7 and Ap
profiles in [MSFC Table 3, December 2026](https://www.nasa.gov/wp-content/uploads/2026/12/dec2026f10-prd.txt).
These are sensitivity cases. The percentiles describe the indices, with no implied lifetime
probabilities or ordering. The [forecast method](https://www.nasa.gov/solar-cycle-progression-and-forecast/)
uses 13-month smoothing. We use each flux for both previous-day and centered 81-day inputs
and Ap as daily Ap. Smoothing removes storm and solar rotation variability and can bias
mean density low where density is convex in flux.

The [numeric rows](priv/dec2026.txt) are US government prediction data from NASA Marshall,
retrieved 2026-12-23, with headings removed and LF endings. Original SHA-256
`bec570473ccaea767c32d9ac1b069d8034107513033c8641b79911583049b050`,
shipped SHA-256 `dc9b81dbe3a675bb6790e4236107a9711a131531fb7bc250444ea1473f0d57f2`.
Observed-flux convention is inferred from the [input series](https://www.nasa.gov/wp-content/uploads/2026/12/dec2026f10-smt.txt).
January and July 2026 values 151.2 and 136.0 sfu closely match [GFZ](https://kp.gfz.de/app/files/Kp_ap_Ap_SN_F107_since_1932.txt)
observed means 151.106 and 136.219 versus adjusted 146.303 and 140.642. No extra annual
distance correction is applied.

Nodes are month starts from June 2026 to October 2041. For longer horizons the trailing
132 months repeat by calendar month (`synthetic_extension` in the prepared weather identity).
There is no backward extrapolation. Use one of the following alternatives.

- Pass `forecast: Orbital.Lifetime.Forecast.parse!(File.read!(path))` for a newer
  six-column prediction with consecutive months in the same layout.
- Add `"cases" => %{"nominal" => [[t0, 110, 105, 8], [t1, 130, 125, 12]], "quiet" => "low"}`
  to the input. Rows are UTC epoch seconds, previous observed F10.7, centered observed
  F10.7 and daily Ap. Prepared values interpolate linearly, without an additional lag.
  Strictly increasing epochs must span the whole horizon. Constant bands `low`, `moderate`,
  `high` use [ECSS-E-ST-10-04C Rev.1 Table 6-3](https://ecss.nl/wp-content/uploads/2020/07/ECSS-E-ST-10-04C-Rev.1%2815June2020%29.pdf).
- Pass `weather: %{"nominal" => prepared}` for a prepared
  [MsisWeather](../orbital_astro/lib/orbital/astro/reference_data/msis_weather.ex),
  including daily file data. File cases stop steps at each three-hour slot.

## Equations and verification

The Cartesian conversion averages 128 midpoint samples over one centered Kepler period
under J2 gravity. The state is mean osculating a, ex = e cos ω, ey = e sin ω, inclination
and ascending node Ω. First-order secular rates (Vallado, *Fundamentals of Astrodynamics
and Applications*, §9.6) rotate Ω and the eccentricity vector analytically around the
midpoint drag update. For p = a(1−e²), F = 1.5 J2 n (R/p)², the rates are −F cos i and
F(5 cos² i − 1)/2. The adaptive midpoint step targets at most 2 km of a loss, shrinks near
the threshold, retries above 4 km and respects profile knots, 0.36 rad of apsidal or
Sun-relative node motion, and a 3.618-day cap. Its fractional day approximates the golden ratio conjugate to spread
UT samples across the day.

NRLMSISE-00 samples geodetic positions with uniform Earth rotation at 7.292115e-5 rad/s,
zero rotation angle at the input epoch. Drag uses the full velocity relative to co-rotation.
For perturbing acceleration f, angular momentum h and velocity v, average
2a²(v·f)/μ and (f×h + v×(r×f))/μ, accounting for rotation of the node basis and
normal acceleration. The periodic trapezoid rule uses dM/dE = 1 − e cos E and
12 nodes plus four per started 100 km of ae beyond 20 km.

Mean osculating a differs from the radius needed by the density model. In the circular
limit the virial relation gives ⟨1/a⟩ = ⟨1/r⟩ + 3⟨U₂⟩/μ for the J2 potential term
U₂ = μ J2 R²(3 sin² latitude − 1)/(2r³). The resulting mean radial offset is
3 J2 R²(1 − 3 cos² i)/(4a). Linearizing the radial and transverse equations about
the circle gives a forced radial oscillator at twice the orbital frequency with forcing
−3 n² J2 R² sin² i cos(2u)/(4a), u the argument of latitude. Add the particular solution
J2 R² sin² i cos(2u)/(4a) to the offset at the density probes only. This approximation
omits eccentricity-dependent short-period terms. At 550 km it reduced the 90-day
semimajor-axis loss error from 8.9% to 1.4% before step refinement.

The nonrotating exponential check uses independent Simpson integration of the scalar
rates in [Frey, Colombo and Lemmens (2019)](https://re.public.polimi.it/retrieve/e0c31c0d-5518-4599-e053-1705fe0aef77/FREYS_OA_02-19.pdf)
through e = 0.2 and the exact circular rate. No published lifetime fixture was used.
The table compares independent Cartesian DOP853 (180 s cap) with averaged propagation
over 90 days from 2026-07-01 using the nominal forecast. Initial osculating node is 23°,
argument of latitude 40°, inclination 51.6° except 97.6° at 550 km. B = Cd A/m in m²/kg.
Losses in km list numerical then averaged values.

The last columns give absolute percentage changes in predicted a loss when halving the
time step and when doubling the number of quadrature nodes separately.

| Perigee km | e | B | a loss | Perigee loss | Half step | Double nodes |
|---:|---:|---:|---:|---:|---:|---:|
|350|0|0.004|9.457 / 9.453|8.735 / 8.737|0.018%|0.0016%|
|450|0|0.020|7.395 / 7.388|6.641 / 6.634|0.006%|0.0018%|
|550|0|0.040|2.504 / 2.508|2.405 / 2.415|0.009%|0.0011%|
|300|0.02|0.010|14.746 / 14.742|3.788 / 3.760|0.042%|0.00002%|
|250|0.10|0.010|20.607 / 20.633|0.411 / 0.547|0.068%|0.00012%|

At 550 km the Sun-synchronous plane changes local time slowly, allowing long steps.
Each orbit average samples a single UT. With a 6.37-day cap the half-step change was
2.24%. Averaging eight UT and longitude phases per evaluation while holding the day,
solar direction and weather fixed reduced it to 0.23%, implicating sparse UT sampling.
The shorter cap gives 2.508 km against 2.510 km at one hundredth of the step.
In the most eccentric case the perigee loss is small and resolved only to about 0.15 km.

Adding Sun and DE440 Moon gravity and cannonball radiation pressure (Cr 1.3, Cd 2.2)
changed the 300 km eccentric case's perigee loss by 0.063 km. This check cannot bound
[resonant or large-area behavior](https://arxiv.org/abs/1805.03907).
From 300 km circular with B = 0.01, numerical and averaged lifetimes were 63.83 and
63.93 days. From 330 km circular at the same B, a 60-day requirement gave about
17.2 m/s. Numerical trials 1 m/s outside the bracket gave 62.9 and 57.1 days.

## Reproduction and cost

```sh
tools/test --jobs 1 --only-changed orbital_lifetime
packages/orbital_astro/native/msis/build
LIFETIME_NATIVE=1 tools/test --jobs 1 --only-changed orbital_lifetime -- --include integration
(cd packages/orbital_lifetime && mix run dev/bench.exs)
```

The optional native kernel must be loaded before use. The default picks it when loaded,
otherwise Elixir. Select explicitly with `backend: :native` or `backend: :elixir`.
Warm medians of three runs on an M1 Pro, Erlang 29, Elixir 1.20, include preparation and
reporting for three default cases at B = 0.0022. The native horizon is 25 years and the
Elixir horizon two years. Costs use total simulated case-years including early stops.

| Backend | Perigee / apogee km | Density calls/year | ms/year |
|---|---:|---:|---:|
|Native|500 / 500|2600|8.59|
|Native|250 / 1723|7393|23.51|
|Elixir|500 / 500|2580|76.09|
|Elixir|250 / 1723|8979|272.67|

The 25-year example including all three cases and both nominal-case searches took 6.65 s
with native density. The benchmark prints the brackets and timings.

## Reentry

Use `Orbital.Lifetime.reentry!/2` for a prediction of the **first descending WGS-84
geodetic interface crossing**. The default is 80 km, an altitude used in
[reentry assessments](https://openportal.isti.cnr.it/data/2018/443316/2018_443316.pdf#page=24).
The object may break up earlier. The model holds mass, attitude and effective drag
area constant through the crossing.

```elixir
entry = %{
  "epoch_s" => 852033600,
  "orbit" => %{"perigee_km" => 195, "apogee_km" => 195, "inclination_deg" => 51.6,
               "raan_deg" => 23, "argument_of_perigee_deg" => 40,
               "mean_argument_of_latitude_deg" => 40},
  "mass_kg" => 100, "area_m2" => 1, "drag_coefficient" => 2.2,
  "cases" => %{"nominal" => "moderate"},
  "uncertainty" => %{"drag_log_sigma" => 0.1, "seed" => 1, "samples" => 200}
}

report = Orbital.Lifetime.reentry!(entry, max_concurrency: 4)
report["nominal"]["reentry_epoch_s"]
report["sampled"]["percentiles"]
report["footprint"]["basis"]
```

The two orbit formats and physical limits above apply, with these changes.

- Mean elements require `mean_argument_of_latitude_deg` (M + ω, −360 to 360).
  Cartesian J2000 vectors already carry phase. Start above the interface. A low
  perigee can trigger immediate numerical propagation. Use `interface_km` from 60
  to 150 and `horizon_years` (default 1, maximum 100, end by 3155716700 UTC seconds).
  A short forecast with daily weather is preferable near reentry.
- Supply a `nominal` case. Other cases are deterministic weather sensitivities.
  The same prepared weather drives both phases. The terminal propagator respects
  weather knots and three-hour slot boundaries. Pass `eop:` an EarthOrientation.Timeline
  covering all queries, including the reference track. Nominal IERS rotation assumes
  zero UT1−UTC, pole offsets, polar motion and excess length of day. Four-hour celestial
  pole tables are prepared in blocks of up to seven days for the default timeline.
- The mean conversion also averages the sine and cosine of M + ω after subtracting
  centred secular drift. At each midpoint the phase rate is n + ω̇ + ¾ J₂ n (R/p)²
  √(1−e²)(3 cos² i−1), with p = a(1−e²). The existing averaged density probes retain
  the uniform rotation convention. A loss exceeding `handoff_loss_km` (default 1 km
  per revolution), or mean perigee reaching max(120, interface + 20) km, ends averaging.
  The latter uses the mean radius convention above.
- Fixed-point inversion removes short-period terms by re-averaging trial Cartesian
  states. The handoff reports absolute closure errors in km for a (≤0.001),
  dimensionless x and y (≤1e-7), and radians for i, node and u (≤1e-6).
  Direct entry from Cartesian input preserves that state and has null inversion error.
  DOP853 integrates J2 gravity and co-rotating NRLMSISE-00 drag, with an adaptive
  search for the altitude crossing and dense-output bisection to a 1 ms bracket.
  This tolerance describes event location along the computed orbit only.

### Reading the windows

The JSON-safe `reentry_prediction.v1` report gives UTC seconds since J2000 noon for
epochs, seconds for durations and epoch shifts, and degrees for geographic points.
A censored nominal run has no crossing by the horizon and no heuristic or footprint.
A sensitivity shift is null if either epoch is unavailable.

- `heuristic` gives ±`heuristic_fraction` (0–1, default 0.20) of nominal remaining
  time. [ESA describes this convention and its limits](https://blogs.esa.int/rocketscience/2018/03/28/why-its-tough-to-predict-reentries/).
  It already reflects multiple sources of error. It carries no guaranteed coverage
  and is never added to the sampled spread.
- `sampled` is null by default. Under `uncertainty`, set `drag_log_sigma` for the
  effective Cd A/m multiplier. Constant density bias is exactly degenerate with
  that multiplier. Set `time_log_sigma` only for additional residual error on
  remaining time. Both use independent exp(σ Z) factors for standard normal Z
  (median 1, σ from 0 to 1, default 0). Time scaling changes only adjusted epochs.
  Each draw retains its physical epoch and point.
- Optional `state_covariance` is a symmetric positive semidefinite 6×6 matrix in
  J2000 [x,y,z,vx,vy,vz] order, in km and km/s, at the initial epoch. The factor
  multiplies six independent standard normals before mean conversion. Invalid
  realizations fail the run. No covariance or attitude uncertainty is inferred.
  `weather_weights` maps case names to nonnegative relative weights with positive
  sum. A draw selects one whole profile, independently of the other inputs.
  Without weights every draw uses nominal weather. The monthly forecast percentiles
  do not define a joint distribution or resolve storms.
- `samples` defaults to 200 (2–10000), `seed` to 1 (0–2147483647). Draws use
  explicit exsss state before parallel dispatch (default up to four workers).
  The p05, p50 and p95 adjusted epochs use nearest ranks. Each includes the shift
  from the first half of the ensemble and a central 95% binomial order-statistic
  interval for sampling uncertainty in that quantile. Null endpoints are unbounded.
  If any draw is censored, percentiles and the footprint are withheld. Time scaling
  can change rank order even for a censored draw.
- `sensitivities` varies one log multiplier by ±σ or one covariance factor column
  by ±1 at a time, and compares each named weather case to nominal. These shifts
  can be asymmetric. They are not additive shares of variance.

The footprint is **context, not an impact corridor**. Its basis is sampled p05–p95
when available, otherwise the heuristic when sampling is off. For spans up to one
day, the reference circle uses the nominal interface radius and angular momentum
direction, circular mean motion and secular J2 node drift. It passes through the
nominal point and is projected to WGS-84 at intervals up to 30 seconds. Longer
windows use only a latitude envelope. The largest nominal or sampled plane latitude
plus 1° allows for ellipsoid and pole tilt through 2100 under ordinary Earth orientation.
Longitude coverage is not guaranteed. Phase errors accumulate over long leads.
Use physical sample points to inspect the spread away from the reference circle.

### Fitting drag and using GP records

Use the distribution package for [TLE or OMM input](../orbital_sgp4/README.md).
Given chronological decoded SGP4 elements from one object, convert each at its own
epoch. The transformation to J2000 is essential. B* is not a physical drag coefficient.

```elixir
alias Orbital.{Lifetime, Sgp4}
alias Orbital.Foundation.{Epoch, Frame}
policy = Orbital.Astro.EarthOrientation.Timeline.nominal()
history = for elements <- records do
  {:ok, model} = Sgp4.init(elements)
  {:ok, state} = Sgp4.state_at(model, elements.epoch,
    frame: Frame.earth_inertial_j2000(), policy: policy)
  {Epoch.to_seconds(state.epoch), %{"position_km" => Tuple.to_list(state.position_km),
                                  "velocity_km_s" => Tuple.to_list(state.velocity_km_s)}}
end
weather = %{"nominal" => prepared_weather}
fit = Lifetime.fit_drag!(history, weather: weather)
{epoch, orbit} = List.last(history)
b = fit["effective_cd_area_mass_m2_kg"]
Lifetime.reentry!(%{"epoch_s" => epoch, "orbit" => orbit, "mass_kg" => 1,
                    "area_m2" => b / 5, "drag_coefficient" => 5,
                    "horizon_years" => 16 / 365.25}, weather: weather)
```

The last call represents the fitted ratio with unit mass. Supply weather spanning
the history and prediction. The fit needs at least three strictly increasing
epochs, mean perigee above 120 km and positive net semimajor-axis loss exceeding
√2 × `noise_km` (default zero). Use a short arc without maneuvers. Each segment
restarts at its observed mean state. Golden-section search in log Cd A/m minimizes
the sum of squared final mean-a residuals in km, assuming a single minimum over
`bounds:` (default {1e-6, 0.25} m²/kg). Check `at_bound`, residuals and scatter.
Adjacent segments share observations. The scatter supplies no formal uncertainty
on the fitted ratio or its future value.

### Reentry verification

From 2027-01-01 UTC with moderate constant activity, Cd A/m = 0.022 m²/kg,
Ω = 23°, ω = u = 40°. The direct run starts at the same inverted state and uses
numerical forces throughout. The loss columns compare integrated mean-a change
over the first revolution from handoff, with numerical endpoints re-averaged.
The final column is the larger absolute time change for 0.5 and 2 km/rev.

| Mean altitudes km | i ° | Direct s | Hybrid s | Direct loss km | Averaged loss km | Max shift s |
|---|---:|---:|---:|---:|---:|---:|
|220 / 220|51.6|222231|222359|1.0740|1.0789|128|
|320 / 320|97.6|3572183|3570239|1.0547|1.0551|448|
|210 / 480|51.6|1897679|1896568|1.0045|1.0044|325|
|345 / 345|51.6|5175684|5184148|1.0373|1.0595|127|

These cases meet max(300 s, 0.5% of remaining time), 3% loss agreement and
600 s threshold sensitivity. They do not bound other orbits. At 150 km a
separate 10 s maximum-step replay agrees to 10 m at the predicted time.
Independent rotation and geodetic checks use PyERFA 2.0.1.5. From 170 km,
200 drag-only draws with σ = 0.1 and seed 1 gave median and 95th percentile
distances of 64 and 709 km to the nearest sampled track point, including draws
outside the central window (6371 km great-circle convention).

At the same handoff epoch, project hybrid minus direct position onto the direct
radial, transverse and orbit-normal axes. Along-track seconds divide the transverse
projection by transverse speed. The radial projection includes curvature when
phase separation is large. The final column compares the two crossing locations
at their respective epochs on the short case only.

| Mean altitudes km | Radial km | Along-track km | Normal km | Along-track s | Interface separation km |
|---|---:|---:|---:|---:|---:|
|220 / 220|+0.04|+2.82|−0.29|+0.36|925|
|320 / 320|−0.61|+53.04|+0.29|+6.83|—|
|210 / 480|−2.21|+192.58|+6.24|+24.60|—|
|345 / 345|−174.80|−1517.68|−18.92|−194.95|—|

Even the 220 km case accumulates 128 seconds of timing error by the interface,
so a small phase discrepancy at handoff does not guarantee a precise location.

From 160 km and two later states of the same trajectory, 200 draws per start
(seed 1) give these p05–p95 widths in seconds. Brackets propagate the marginal
95% order-statistic intervals by subtracting opposite endpoints. These ranges
do not overlap across starts for each source. They are not joint 95% intervals.

| Elapsed s | Drag σ = 0.1 alone | Residual time σ = 0.1 alone |
|---:|---:|---:|
|0|5705 [4577, 8582]|5959 [5462, 8813]|
|9000|2902 [2141, 4427]|3336 [3058, 4934]|
|15000|989 [767, 1480]|1588 [1455, 2348]|


The heuristic width stays at 40% of predicted remaining time. A separate four-day
fit to daily numerical states from 300 km recovered 0.02213 m²/kg (0.59% high).

The [historical replay](../orbital_dynamics/test/orbital_dynamics/reentry_test.exs)
uses catalog object 59681. The [Space Reentry Catalog](https://planet4589.org/space/reentry/reentry2.html)
lists 2026-01-22 22:31 UTC. Treat that as a catalog estimate, without assuming an
independently measured 80 km crossing. Each fit uses the last five distinct sets
at or before a cutoff 7, 3 or 1 days ahead of that epoch. Observed weather and
centred flux include future information, so this tests retrospective reconstruction.
Positive error means late relative to actual remaining time.

| Lead days | Fitted Cd A/m m²/kg | Relative error | Catalog time inside ±20% of prediction |
|---:|---:|---:|---|
|7.084|0.010828|+15.0%|yes|
|3.372|0.011215|+21.6%|yes|
|1.709|0.014135|−11.8%|yes|

- [Element pairs](../orbital_dynamics/test/fixtures/reentry/59681.tle) are USSPACECOM
  [basic GP data](https://www.space-track.org/documentation) via CelesTrak.
  Extract the two numbered lines for 59681 from each `raw-data/tle-data.txt` snapshot
  in the [archive](https://github.com/jtmiclat/celestrak-historical/tree/2d51526a9a4d4b49931d6627874c8fa0d1344ca6),
  from 5638e18471e65d02d72375dd2fe3d4bfe5843aaa through that revision inclusive.
  Sort by element epoch, deduplicate identical records and use LF endings.
- [Daily profile](../orbital_dynamics/test/fixtures/reentry/weather.json) derived from
  [GFZ Helmholtz Centre for Geosciences](https://kp.gfz.de/app/files/Kp_ap_Ap_SN_F107_since_1932.txt),
  [Matzka et al. 2021](https://doi.org/10.1029/2020SW002641),
  [Kp data](https://doi.org/10.5880/Kp.0001), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
  Observed flux from the Dominion Radio Astrophysical Observatory and Natural Resources Canada.
  At each UTC noon from January 9 through February 9, 2026 use previous-day F10.7obs,
  centred 81-day arithmetic mean F10.7obs rounded to five decimals and current Ap.
  Interpolate linearly. Sunspot numbers are excluded.

Run from the repository root after building the native kernel as above.

```sh
REENTRY_METRICS=1 LIFETIME_NATIVE=1 tools/test --jobs 1 --only-changed orbital_lifetime -- --include integration
REENTRY_METRICS=1 tools/test --jobs 1 --only-changed orbital_dynamics -- --include integration test/orbital_dynamics/reentry_test.exs
(cd packages/orbital_lifetime && mix run dev/reentry.exs)
```

Warm median seconds over three native runs on the same machine as above,
including sensitivities and report construction, using the example at two heights.

| Lead days | 50 serial | 50, four workers | 200, four | 800, four |
|---:|---:|---:|---:|---:|
|1.08|4.12|1.42|4.82|17.63|
|31.99|7.18|2.20|7.35|28.12|

The short nominal run took 545 numerical steps and 8173 density evaluations,
about 78 ms per simulated day. Mean conversion took 0.71 ms. Building a 1008-point
track took 5.1 ms. Fitting four daily intervals took 23 ms total.
