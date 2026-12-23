# Orbital lifetime

`Orbital.Lifetime` predicts mean perigee crossing times for Earth LEO and tests a disposal
deadline. Runs are offline and deterministic for a given model, backend and weather series.
This is a mission-design screen. It does not establish regulatory compliance or predict a
ground impact, uncontrolled reentry window or survival probability.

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
