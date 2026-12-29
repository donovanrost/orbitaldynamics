# orbital_link

See [optical crosslinks](#optical-crosslinks) for vacuum links and [optical ground links](#optical-ground-links) for atmospheric paths.

Compute reciprocal antenna gain, polarization coupling and point-geometry budgets for a fixed one-way downlink mode. Gain is absolute in dBi. A pointing or polarization loss is a positive quantity in dB.

For scheduled uplink reception and downlink transmission see the [transceiver guide](../orbital_mission_analysis/docs/mission_planning/transceiver.md).

## Select a symbol rate

Declare one modulation and coding scheme and the symbol clocks the radio supports.
For this QPSK rate-half example the receiver threshold and net information bits
per channel symbol come from ETSI EN 302 307-1 V1.4.1, clause 6, Table 13
(normal frame, no pilots). The clocks and loss allowances are example inputs.

```elixir
mode = %{
  "id" => "dvbs2_qpsk_half", "source" => "ETSI EN 302 307-1 V1.4.1 §6 Table 13, normal frame, no pilots",
  "symbol_rates_sps" => [250_000, 1_000_000], "roll_off" => 0.25,
  "net_bits_per_symbol" => 0.988858, "implementation_loss_db" => 1.0,
  "modulation_loss_db" => 0.0, "threshold" => %{"basis" => "es_n0", "value_db" => 1.0,
    "target" => %{"metric" => "per", "probability" => 1.0e-7}}
}
{:ok, frontier} = Orbital.Link.Transmission.prepare(mode, 1_250_000, 2.0)
{index, margin_db} = Orbital.Link.Transmission.evaluate(frontier, 64.0)
%{symbol_rate_sps: clock, information_rate_bps: rate} = Orbital.Link.Transmission.row(frontier, index)
```

The result identifies the fastest eligible clock and remaining margin in dB.
Here the 1 Msymbol/s clock delivers 988,858 information bit/s. Nominal SRRC
bandwidth is symbol rate times one plus roll-off. When no clock fits the allocation, preparation returns
`{:error, :no_rate_fits_allocation}`. Below the first closure threshold the evaluator returns
`{:below_threshold, negative_margin_db}`. For an Eb/N0 source, use
`"basis" => "eb_n0"` and supply `reference_bits_per_symbol` inside the threshold.
This counts the bits used to define the published Eb. Net bits per symbol
already includes framing, headers, pilots and channel coding.

For a point budget set `rf_link.transmission` to the declaration and
`rf_link.allocated_bandwidth` to a quantity in Hz. The policy specifies minimum
elevation and required margin. Each declared receiver or modulation loss is
charged once after received Es/N0. The derived fields give the evaluated clock
(the slowest eligible clock on RF failure), its required C/N0 including policy,
delivered-bit Eb/N0, supported information rate and volume. Volume extrapolates
the sampled rate across the declared duration. A failed RF or elevation check
yields zero supported rate and volume. Historical efficiency-based inputs remain
available for replay of existing v1 evidence.

The [synthetic radio catalog](priv/examples/radio_catalog) binds two symbol
clocks and the scalar performance facts to a QPSK modem. Pass the binding variant, resolved
parameters, mode identifier and document locator to `Orbital.Link.Transmission.Component.mode/4`.

## Sample an antenna

```elixir
alias Orbital.Link.{Antenna, Polarization}
alias Orbital.Link.Antenna.{Mount, Table}
alias Orbital.Link.DownlinkLinkBudget.AntennaTerms

patch = Antenna.cosine_hpbw(6, 80, -20)
mount = Mount.prepare({1, 0, 0, 0})
toward_station = Mount.direction(mount, {1, 0, 0})
Antenna.gain_dbi(patch, toward_station)  # -20 dBi at 90° off boresight

wave = Polarization.state(:rhcp, 3)
coupling = Polarization.plf(wave, Polarization.state(:rhcp), 0)
{:ok, terms} = AntennaTerms.fold({patch, toward_station},
  {Antenna.isotropic(3), {0, 0, 1}}, coupling, 1.5)
```

Use `terms.transmit_gain_dbi` and `terms.receive_gain_dbi` as peak gains in `DownlinkLinkBudget.build/2`, and `terms.explicit_losses_db` as its **total** loss. The helper includes the 1.5 dB supplied above exactly once. Its breakdown preserves both pointing losses and polarization loss. The budget's EIRP field then uses the transmit peak. For directional EIRP use `AntennaTerms.eirp_dbw/3` with the sampled gain. `g_over_t_db_k/2` uses the supplied system noise temperature at that look direction. Orthogonal polarization gives `{:error, :no_link}`. A peak or total outside the budget's declared envelope returns a distinct error.

Angles are degrees. Boresight is +Z. Azimuth runs from +X toward +Y. Each gain lookup takes a unit vector **from that terminal toward its peer**. Express attitude and mount in one common frame before preparing a rotation. For a ground terminal this can be the local ENU frame. For polarization, use one Tx-to-Rx propagation direction for both matched-wave states. Supply major-axis references in that common frame using `Mount.reference/2`. `Polarization.relative_tilt/4` gives the projected wave-minus-receiver axis angle, including any supplied Faraday rotation. An undefined transverse axis yields an error. `plf_bounds/2` gives best and worst coupling when roll is unknown.

## Patterns and files

Options include constant gain, forward cosine power, circular Gaussian and sampled data. The cosine HPBW is the full width at half power (3.0103 dB down). The Gaussian has 3.000 dB loss at half its specified width. For a dish, aperture efficiency and diameter determine boresight gain, and the empirical beamwidth coefficient is adjustable. Analytic floors approximate the far sidelobes. All models describe one frequency and omit off-axis changes in axial ratio, cross-polar patterns, blockage, mutual coupling and near-field effects.

```elixir
{:ok, cut} = Table.from_csv("theta_deg,gain_dbi\n0,6\n90,-12\n180,-20\n")
Antenna.gain_dbi(cut, 45, 270)  # -3 dBi
```

Use the `theta_deg,phi_deg,gain_dbi` header for a regular full-sphere grid, and `realized_gain_dbi` when gains already include impedance mismatch. Both quantities must represent total gain summed over polarization components. Avoid counting impedance or polarization mismatch twice. Gains interpolate in dB across the azimuth seam. The table retains the source SHA-256. See `Orbital.Link.Antenna.Table` for coverage, pole and size requirements.

The [example antenna catalog](priv/examples/antenna_catalog) contains independently usable S-band patch and X-band dish records with source documents, a measured-pattern example and scalar model bindings. Load its member bytes with `Orbital.Components.Catalog.layer/2` using layer ID and namespace `antenna`, then compose and resolve the desired binding. Pass the binding's variant and resolved map to `Antenna.Component.pattern/2`. Use `Component.fidelity_declarations/0` for a fidelity report. Confirm the operating frequency against the source record. The dish's measured G/T and noise temperature are distinct sourced facts.

## Atmospheric losses

Prepare once for a station, carrier and annual exceedance percentage. The result at
each elevation describes the attenuation exceeded for that percentage of an average
year with the satellite fixed at that elevation. To estimate pass availability,
weight exceedance probabilities by time at elevation as described in P.618-14 §8.

From the package directory, load the two caller-supplied coefficient files and
the [synthetic site snapshot](priv/examples/atmosphere/synthetic_site.json).
Download the two files from the [ITU-R P.676-13 publication](https://www.itu.int/oth/R1101000002/en)
and set `P676_PART1` and `P676_PART2` to their local paths.

```elixir
alias Orbital.Link.Atmosphere
alias Orbital.Link.Atmosphere.{Site, Coefficients}
{:ok, tables} = Coefficients.parse(File.read!(System.fetch_env!("P676_PART1")),
  File.read!(System.fetch_env!("P676_PART2")), "ITU-R P.676-13")
{:ok, site} = Site.parse(File.read!("priv/examples/atmosphere/synthetic_site.json"))
link = %{frequency_ghz: 14.25, polarization: {:linear, 0}, antenna_diameter_m: 1.0,
  antenna_efficiency: 0.65}
{:ok, profile} = Atmosphere.prepare(site, link, 0.1, tables)
{:ok, result} = Atmosphere.evaluate(profile, 30.0)
```

The combined model covers 5–90° elevation, 0.01–50% exceedance and 4–55 GHz.
At 1–4 GHz (exclusive of 4), declare `scintillation: :omitted`; the result records
the omission. Linear tilt is measured from local horizontal and circular polarization
uses 45°. Rain uses P.838-3 and P.618-14, scintillation uses P.618-14, and cloud
liquid water uses P.840-9. The model combines these terms with P.676-13 Annex 2
statistical gas using P.618-14 equations 65–68. Rain enters through 5% inclusive.
Absorbing loss, used for sky brightness, excludes scintillation.

Supply gas and cloud statistics at the larger of 5% and the requested percentage.
The annual rain rate is at 0.01% and wet refractivity is the annual median. The
site can supply `isotherm_0c_height_km` in place of rain height, or
`humidity_temperature_c` and `humidity_percent` over liquid water in place of
median wet refractivity. The humidity route uses mean surface pressure. For
`gas_route: "mean"`, omit `gas_percent` and the three percentile surface fields
and supply the mean integrated vapour column. Evidence identifies attenuation at
mean conditions. Each numeric input can be an object with a numeric `value` and
a `source` or `version` override. Dataset references pin the raw input bytes.

For a point budget, put `Map.put(result, "other_losses_db", other_losses_db)` in
`rf_link.atmosphere`. Include the antenna bridge's total in other losses if
applicable. Omit `rf_link.explicit_losses` to derive the charged total, or
supply the matching value. Supply ground terminal system temperature normally.
To derive it, add `noise_excluding_sky_k` and `sky_coupling` to the atmospheric
object and omit the ground terminal temperature. P.618-14 §3 gives the brightness
at the computed absorbing loss, using 275 K mean radiating temperature or the
site's optional `sky_surface_temperature_k` in equation 70.

Artifact validation checks frequency and elevation bindings, model branches,
combined losses, sky-noise arithmetic, dataset reference format and artifact
identity. To reproduce the individual loss predictions, prepare and evaluate
again with the site and coefficient bytes identified by the two dataset references.

### Annual site climatology from digital maps

For a site without a local snapshot, use `Atmosphere.Climatology`. Obtain the
supplements directly from ITU-R and follow the applicable licence. Keep all
maps, excerpts and prepared caches private, outside the repository. Do not
redistribute them. The library never fetches data.

Extract the nested ZIPs and put the following **unchanged files** together
in one directory. Preserve spelling, case and line endings. The reader checks
each file against the [SHA-256 manifest](lib/orbital/link/atmosphere/climatology/sha256.txt).

| Product | ITU-R publication and files |
|---|---|
| `:rain` | [P.837-8](https://www.itu.int/rec/R-REC-P.837-8-202509-I/en) Maps → R001 Maps → `R001.TXT`. The [P.837-7](https://www.itu.int/rec/R-REC-P.837-7-201706-S/en) file is identical. Declare `rain_edition: "P.837-7"` when using that edition. |
| `:isotherm` | [P.839-4](https://www.itu.int/rec/R-REC-P.839-4-201309-I/en) `h0.txt`. Rain height adds 0.36 km. |
| `:wet` | [P.453-14](https://www.itu.int/rec/R-REC-P.453-14-201908-I/en) NWET Maps → Annual → `NWET_Annual_50.TXT`. |
| `:terrain`, `:geoid` | [P.1511-3](https://www.itu.int/rec/R-REC-P.1511-3-202408-I/en) parts 1 and 2, `TOPO.dat` and `EGM2008.txt`. |
| `:cloud` | [P.840-9](https://www.itu.int/rec/R-REC-P.840/en) Part 01, annual `L_*.TXT` percentiles. |
| `:gas` | [P.2145-0](https://www.itu.int/rec/R-REC-P.2145/en) Part 01, annual P, T, RHO and V percentile and mean files, `PSCH.TXT`, `TSCH.TXT`, `VSCH.TXT` and one copy of `Z_ground.TXT`. |
| Optional `:vapour` | [P.836-6](https://www.itu.int/rec/R-REC-P.836-6-201712-I/en) `TOPO_0DOT5.txt` and annual RHO, V and VSCH `*_v4.txt` maps. |
| Optional `:lognormal` | [P.840-9](https://www.itu.int/rec/R-REC-P.840/en) Part 14, `mL.TXT`, `sL.TXT` and `PL.TXT`. |

Use the link and P.676 tables from the preceding example.

```elixir
alias Orbital.Link.Atmosphere.Climatology
dir = System.fetch_env!("ITU_MAPS")
{:ok, maps} = Climatology.prepare(dir)
point = %{latitude_deg: 51.5, longitude_deg: -0.14}
{:ok, site} = Climatology.site(maps, point, 0.1)
{:ok, profile} = Atmosphere.prepare(site, link, 0.1, tables)
{:ok, result} = Atmosphere.evaluate(profile, 30.0)

# Reuse a trusted local cache across VM restarts.
file = Path.join(dir, "annual.cache")
File.write!(file, Climatology.dump(maps))
{:ok, restored} = Climatology.load(File.read!(file))
results = Climatology.sites(restored, [point, Map.put(point, :msl_km, 0.1)], 0.1)
```

Coordinates are geodetic degrees, positive north and east. Longitude wraps.
Supply `:msl_km` above mean sea level or `:ellipsoid_km` for a WGS84 ellipsoidal
height (the convention of `SurfaceSite.altitude_km`). The latter subtracts geoid
undulation. Omit both for terrain height. The gas route defaults to
`"at_probability"`. Pass `gas_route: "mean"` for mean conditions or
`sky_surface_temperature_k:` for a measured local temperature. The site dataset
attributes fields to editions and identifies the normalized request and map
collection. Retain `maps.manifest` with the site for file-level provenance.

Default preparation includes annual gas and cloud levels 5, 10, 20, 30 and
50%. The combined model applies the 5% floor automatically. To query the
full annual tables independently, select `range: :all`. The methods follow
[P.1144 Annex 1](https://www.itu.int/rec/R-REC-P.1144/en) for spatial
interpolation and interpolate linearly in log probability between levels.
P.2145 and P.836 scale the four corners to station altitude before spatial
interpolation. P.836 uses its own terrain grid at those corners and supplies
an independent vapour estimate. P.676 uses P.2145 for its complete gas inputs.

```elixir
products = Climatology.default_products() ++ [:vapour, :lognormal]
{:ok, full} = Climatology.prepare(dir, products: products, range: :all)
{:ok, {density_g_m3, column_kg_m2}} = Climatology.lookup(full, point, {:vapour, 0.15})
{:ok, liquid_kg_m2} = Climatology.lookup(full, point, {:cloud, 0.015})
{:ok, params} = Climatology.lookup(full, point, :lognormal)
```

The lognormal result flags zero attenuation where the P.840 cloud probability
threshold applies. In that case `ml` and `sl` are `nil`. A prepared collection
can be shared across processes for batch queries. Missing data at contributing corners, absent layers and
out-of-range probabilities return errors. File and grid error positions are
one-based. Cache loading checks integrity and the current source pins. Only
load caches you prepared yourself.

For the SG3 ValEx 8.3.0 checks, put all listed files plus the two P.676 tables
(`R11010000020001TXTM.txt` and `R11010000020002TXTM.txt`) in `ITU_MAPS`.
From the repository root run
`tools/test --jobs 1 --only-changed orbital_link -- --include integration test/orbital/link/climatology_validation_test.exs`.
The [benchmark](../orbital_bench/dev/climatology.exs) uses the same directory.

## Workspace dependencies

`orbital_artifact` and `orbital_foundation`. The package provides its budget contract via `Orbital.Link.ArtifactCatalog`.

## Tests

```sh
tools/test orbital_link
tools/gate orbital_link
```

## Capacity over a downlink pass

`Orbital.Link.PassCapacity.prepare/2` prepares the terminals, noise model and clock
thresholds once for a spacecraft/station pair. The mode is the same string-keyed
transmission declaration used by the point budget. For example, given a declared
`mode`, a geometry callback and a downlink contact with its source-window revision:

```elixir
alias Orbital.Link.{Antenna, PassCapacity}

prepared = PassCapacity.prepare(%{
  spacecraft: %{spacecraft_id: "sc", id: "patch", source: "radio spec r2",
    pattern: Antenna.cosine_hpbw(6, 80, -20), polarization: 1},
  ground: %{ground_station_id: "gs", id: "dish", source: "station spec r1",
    pattern: Antenna.gaussian(20, 12, -25), polarization: 1},
  frequency_hz: 2.2e9, transmit_power_w: 10, line_loss_db: 1,
  noise: {:fixed, 250}, mode: mode, allocated_bandwidth_hz: 5.0e6
}, %{minimum_elevation_deg: 5, required_margin_db: 2,
     acquisition_s: 2, acquisition_source: "receiver lock-time spec r1"})

pass = PassCapacity.build(contact, prepared, geometry,
  %{state: "ephemeris-r7", station: "site-r1", attitude: "nadir-mounts-r2"},
  %{max_step_s: 10, time_tolerance_s: 0.001})
candidate = Map.put(contact, "downlink_pass_capacity", pass)
```

The geometry function accepts seconds on the contact time scale. Its result contains
`range_km`, `elevation_deg`, unit `los` from spacecraft to station, and
`spacecraft_axes` and `ground_axes`. Both triads are antenna axes expressed in the
same right-handed frame. PassGeometry mount quaternions follow `Antenna.Mount.prepare/1`
and map parent-frame coordinates into antenna coordinates. +Z is boresight and +X is the polarization reference.
The geometry source identifies the state, station, attitude, mounts and feed-roll
conventions needed to reproduce those axes. A sample may specify `relative_tilt_deg`
and `tilt_source` to supply a measured tilt. `sample/2` returns C/N0 in dB-Hz,
`:masked` below the elevation mask and `:polarization_null` for zero power coupling.

Each eligible clock has a contiguous set of usable intervals after subtracting the
declared lock time at every acquisition. The selected clock maximizes the sum of
net bits over those intervals. Equal volumes select the slower clock. The solver
samples both ends of the contact and bisects detected threshold crossings.
A same-sign excursion between coarse samples can be missed. Choose the maximum
step for the narrowest antenna feature or attitude excursion of interest. Reducing
the crossing tolerance alone only improves transitions the grid detects.

Supply an optional prepared `Atmosphere` at the carrier frequency with a mask of at
least 5°. Receiver noise can then use `{:sky, noise_excluding_sky_k, coupling}`.
The design percentile describes attenuation separately at each elevation.
`elevation_dwell_s` contains 18 dwell times from a piecewise-linear elevation
trace in 5° bins, including zenith in the final bin. For one specified impairment,
`weighted_exceedance_percent/2` weights caller-supplied bin exceedance percentages
by visible time. Pass-level confidence requires additional weather statistics.
[ITU-R P.618-14 §8](https://www.itu.int/dms_pubrec/itu-r/rec/p/R-REC-P.618-14-202308-I%21%21PDF-E.pdf)

The artifact stores potential net information as fractional `supported_bits`.
`replay/3` checks a fresh integration against the artifact using the original
prepared configuration and geometry. `recorder_rows/1` accepts effectively
allocated contacts for one spacecraft on a common clock and emits their usable
half-open intervals. Supply seconds since J2000 on the recorder horizon's time
scale when constructing the contact. Each rate includes framing through the
declared net bits per symbol, so playback efficiency is 1.0.

### Fixed-clock solver boundary

Build and replay use the same [host solver](../../crates/orbital_link_pass/src/lib.rs).
Elixir evaluates the original callback in grid order, then refines elevation
brackets in time order and closure brackets in ascending clock and time order.
Each bracket is completed before the next. Midpoints are cached across
clocks. A callback failure stops sampling immediately. Rust checks the grid
and probe epochs and selects the closing side at equality or termination.
Dwell includes elevation probes and excludes later closure probes. Observed
margins use all evaluated RF values with earliest minimum and latest maximum
on ties. A native continuation stays local to one build. Prepared declarations
and artifacts contain no native handles.

The [Cargo example](../../examples/link_pass_consumer/README.md) uses fixed
receiver noise, analytic antenna patterns and no atmosphere. The Rust radio
accepts isotropic, cosine power and Gaussian gains. Tables and sky noise
remain available through the original ground provider. See the
[measurements and rollback](../../docs/rust.md#fixed-clock-downlink-service).

## Optical crosslinks

`Orbital.Link.Optical` evaluates one directed, far-field vacuum link. Prepare
once per terminal pair and operating policy. The packed kernel requires
Rust 1.91 or later. This example runs in `orbital_dynamics`, where both
the link and [geometry](../orbital_events/README.md#optical-crosslinks)
packages are available.

```elixir
Code.require_file("../orbital_events/dev/crosslink_support.exs")
alias Orbital.Events.Crosslink, as: C
alias Orbital.Link.Optical, as: O

tx = %{power_w: 0.3, beam: {:aperture, 0.08, 0.2, 1.1}, efficiencies: %{optics: 0.7}}
rx = %{diameter_m: 0.08, obscuration: 0.2, efficiencies: %{optics: 0.7},
       signal_efficiencies: %{coupling: 0.8}, fov_rad: 0.0005, filter_nm: 1,
       bodies: %{sun: {0.00465, 300}, moon: {0.0045, 0.01}, earth: 0.1}}
link = %{wavelength_m: 1.55e-6, bias_rad: 2.0e-6, sigma_rad: 2.0e-6,
         compensation: {:tracking, 0.0001, 0}}
modes = for rate <- [1.0e9, 10.0e9] do
  %{channel_bps: rate, net_fraction: 0.8, detector: :homodyne_bpsk,
    quantum_efficiency: 0.8, ber: 1.0e-9, coding_db: 0, implementation_db: 4}
end
m = O.prepare(tx, rx, link, modes, %{jitter: :mean, margin_db: 1})
a = CrosslinkExample.track(CrosslinkExample.orbit(0, 0))
b = CrosslinkExample.track(CrosslinkExample.orbit(1.2, 0.2))
keys = Enum.uniq(O.columns(m, :ab) ++ O.columns(m, :ba))
scan = C.scan(CrosslinkExample.model(), a, b, CrosslinkExample.sky(1),
              columns: keys, acquisition_s: 5)
outbound = O.evaluate(m, scan, direction: :ab, columns: [:margin_db, :information_rate_bps])
inbound = O.evaluate(m, scan, direction: :ba)
{O.budget(m, C.at(scan, 0)), C.at(outbound, 0), inbound.windows}
```

All numbers above are illustrative. Prepare the reverse direction separately
when its hardware differs. A plain map also works. Supply `count` and a
`columns` map of native-endian f64 binaries with that many entries. Times
(`time_s`) increase strictly, `range_km` is positive and `paa_rad` is the
transmit-to-apparent-beacon separation. Include the receiving endpoint's
angles for enabled bodies. Configure a geometry terminal there so the scan
computes those angles. A missing sunlit Earth angle (−1e300 packed, nil
scalar) means darkness. Supply sorted, nonoverlapping `windows` with
`start_s`, `end_s`, `usable_start_s` and `status` as in the geometry scan.
Use an empty list for samples alone. Scalar `budget/3` takes one decoded
geometry row and an optional direction, defaulting to `:ab`.

### Power and pointing

The on-axis power is transmit watts times both gains, the named efficiencies
and (λ/4πR)² with R in metres. The channel factor is unity. Each efficiency
map contains linear factors in (0,1]. Receiver `efficiencies` include the
filter and common optics. `signal_efficiencies` cover tracking, polarization
and coupling that affect only the signal. Receive gain is (πD/λ)²(1−γ²).
The scalar result includes `terms` and `terms_db` (watts become dBW),
the named factors, beam divergence and per-mode thresholds and margins.
Zero power in dBW is `:negative_infinity`.

* `{:aperture, diameter_m, obscuration, truncation}` uses diameter ratio
  γ for the central stop and α = aperture radius / Gaussian waist radius
  (0.05–2.5, γ ≤ 0.9). Power is specified before truncation. On-axis gain
  is (πD/λ)² · 2(exp(−γα·γα)−exp(−α²))²/α². The normalized annular
  diffraction integral uses πD sin θ/λ and a sampled main lobe with zero
  power past its first null. No sidelobe credit is taken. See Klein and
  Degnan, [Optical antenna gain I](https://ntrs.nasa.gov/citations/19740057847).
* `{:gaussian, divergence_rad}` uses a 1/e² intensity **half-angle** θ,
  gain 8/θ² and relative intensity exp(−2β²/θ²). The aperture model also
  reports its numerical 1/e² half-angle.
* `:none` leaves the whole point-ahead angle uncompensated.
  `{:fixed, offset_rad}` applies a preset along the instantaneous direction.
  `{:tracking, limit_rad, scale_error}` clips the angle at the limit and
  multiplies by 1−scale_error. The absolute residual adds to `bias_rad`
  in worst-case alignment to form β.
* Combine independent jitter sources in quadrature for `sigma_rad` per
  axis. Isotropic Gaussian jitter gives a Rician radial error, Rayleigh
  for zero bias. `:mean` uses mean intensity, including bias. For a
  Gaussian beam this is θ²/(θ²+4σ²) · exp(−2β²/(θ²+4σ²)).
  `{:fade, p}` uses intensity at the radial quantile exceeded with
  probability p (1e-9 through 0.5). Zero jitter is deterministic.
  Static, mean and allocated losses are alternative totals. Never add
  them together. Loss diagnostics and negative margins saturate at
  300 dB of attenuation before planning reserve.

### Background and sensitivity

`bodies` can be empty. Sun and Moon values are {angular radius in radians,
spectral radiance in W m⁻² sr⁻¹ nm⁻¹}. Earth takes radiance alone.
Multiply by clear area, filter width in nm, common throughput and occupied
solid angle. `fov_rad` is the cone half-angle. Sun and Moon use two-circle
overlap in the small-angle plane. The unsigned nearest sunlit Earth angle
cannot resolve partial coverage, so any intersection fills the field.
This conservative step can be missed on a coarse grid. Radiance is uniform.
Phase, occultation and off-axis scatter are omitted. Optional `background_w`
adds a constant detector-plane optical background.

Supply 1–16 modes in strictly increasing order of delivered rate
(`channel_bps * net_fraction`). Thresholds are average incident signal
watts at the detector. Apply `implementation_db` minus empirical
`coding_db` once, both nonnegative. A measured coded threshold normally
sets both to zero. Analytic models take `ber` from 1e-12 to 0.1 and a
quantum efficiency. The supported `detector` values are

* `:homodyne_bpsk`, `:heterodyne_bpsk` and `:dpsk`. For n detected
  photons per channel bit the respective error rates are erfc(√(2n))/2,
  erfc(√n)/2 and exp(−n)/2. These assume local oscillator shot noise
  dominates and neglect background.
* `{:apd_ook, params}` uses equiprobable bits and Gaussian noise.
  Supply fixed `gain` M, `ionization_ratio` k, primary `dark_a`,
  output current noise density `thermal_a_sqrt_hz`, linear on/off
  `extinction_ratio` > 1 and `bandwidth_ratio` (electrical bandwidth
  divided by channel bit rate). The excess factor is kM+(1−k)(2−1/M).
  The Q equation includes signal, background and dark shot noise in both
  states and independent thermal noise.
* `{:counting, m, dark_hz}` uses Poisson counts. Choose 1 for equiprobable
  OOK with the optimal integer threshold or a power of two from 2 to 1024
  for M-PPM with random ties. One PPM symbol carries log₂ M channel bits
  over M equal slots. BER is SER · M/(2(M−1)). See Vilnrotter et al.,
  [Two-Element Optical Array Receiver Field Demonstration, p. 13](https://ipnpr.jpl.nasa.gov/progress_report/42-165/165G.pdf#page=13).
  See also Moision and Hamkins, [Deep-Space Optical Communications Downlink
  Budget, p. 15](https://ipnpr.jpl.nasa.gov/progress_report/42-154/154K.pdf#page=15)
  and the [corrected symbol-error expression](https://tda.jpl.nasa.gov/progress_report/42-159/159L.pdf).
  The bounded sum covers up to 32 background counts per slot including
  dark counts. Dark counts alone above that limit are invalid. If an
  individual sample exceeds the limit, only that mode becomes unavailable.
  This flags a model limit, not a prediction of hardware saturation.
  The scalar mode reports `saturated: true` and `:infinity` for required
  power. A saturated fallback mode has zero rate, unit outage, the margin
  floor less reserve and packed `required_w` of −1. Saturation onset and
  recovery are resolved only to the grid step, even when the interpolated
  margin places a crossing inside that step.
* `{:curve, watts}` or `{:curve, [{background_w, required_w}, ...]}`
  uses measured sensitivity. Supply increasing background values from
  zero through the maximum, with positive nondecreasing required watts.
  Interpolation is linear in watts. No BER or quantum efficiency is needed.

### Capacity and diagnostics

By default only windows are returned as populated results. Request
`columns: :all` or a subset of `received_w`, `on_axis_w`, `background_w`,
`required_w`, `margin_db`, `mode_index` (zero-based), `information_rate_bps`,
`static_loss_db`, `mean_loss_db`, `allocated_loss_db`, `residual_rad` and
`fade_probability`, plus `saturated_mask` (bit i set for each saturated
mode i, encoded as an exact f64 integer). Each window counts usable grid
epochs with any saturated mode in `saturated_samples`, excluding its end.
Samples describe the entire grid, including blocked times. Only the windows authorize potential delivery.

The fastest mode with received power after allocated pointing loss at least
its threshold plus planning reserve wins. Failure reports the slowest mode
and zero rate. Each mode's margin is linear in dB between samples. Crossings
split the usable interval exactly under that interpolation. There is no
switching delay or hysteresis. Reduce the step to resolve rapid changes.
`minimum` and `maximum` are {best policy margin across modes, time in s}.
`:too_short` has nil extrema and zero capacity. Acquisition and gaps never
contribute. `closed_s` and `supported_bits` integrate scheduled segments.
`expected_s` and `expected_bits` weight them by physical success at the
scheduled mode's threshold, without charging reserve or pointing twice.
Success is interpolated per mode for nonzero jitter. Both availability
fractions use usable duration as denominator. These expectations do not
predict correlated outages or a pass-level confidence bound.

After allocation, `Orbital.Link.Capacity.recorder_rows(window.segments, contact_id, source)`
projects the same net-rate segments used by RF. The caller owns allocation,
non-overlap and recorder limits. Routing is handled by the contacts package.
Run [the benchmark](../orbital_dynamics/dev/optical_bench.exs) with
`mix run dev/optical_bench.exs profile` from `orbital_dynamics`. Add
`general` to measure a fixed forward offset, annular aperture and 0.1%
fade allocation over varying residuals. The default measures a tracked
Gaussian beam with mean jitter loss. Preparation is reusable across
pairs. Narrow jitter kernels and large normalized biases can fall back
to direct quadrature and cost more per row.

The [numerical tests](test/orbital/link/optical_test.exs) check Bélisle and
Delisle, [Optical Intersatellite Link, A-15–16](https://publications.gc.ca/collections/collection_2020/isde-ised/Co24/Co24-3-8-1998-4-eng.pdf),
and Ando et al., [Evaluation of Radiation Resistance of Onboard Components
for Future Coherent Optical Satellite Communications, Tables 1–3](https://www.jstage.jst.go.jp/article/lsj/48/1/48_21/_pdf).
The former switches from πD to 2πD in the pointing argument. Tests show
both conventions. The latter supplies an aggregate far-distance antenna
factor in dB. Its linear entry disagrees, so the dB entry sets the reference
for range scaling.

## Optical ground links

Use the same terminal maps and modes as in the crosslink example above.
The [station scanner](../orbital_events/README.md#optical-station-geometry)
always puts the station second. Downlink uses `:ab`, uplink `:ba`.
This example uses a Gaussian uplink and a ground receiver with an illustrative
residual phase coefficient.

```elixir
alias Orbital.Link.Optical.Cloud
policy = %{jitter: {:fade, 0.01}, margin_db: 1}
site = [altitude_m: 1500, telescope_m: 5, profile: :hv57]
down = [direction: :downlink, phase: {:residual, 0.134}] ++ site
up = [direction: {:precompensated, :adaptive}, gain: :minimum_variance] ++ site
ground_rx = %{rx | bodies: Map.delete(rx.bodies, :earth)}
downlink = O.prepare(tx, ground_rx, Map.put(link, :channel, down), modes, policy)
uplink = O.prepare(%{tx | beam: {:gaussian, 15.0e-6}}, rx,
                   Map.put(link, :channel, up), modes, policy)
sample = %{time_s: 0, range_km: 1200, paa_rad: 3.0e-5, elevation_rad: 0.6,
           b_sun_rad: 1, b_moon_rad: 2}
O.budget(downlink, sample)
table = Cloud.table(List.duplicate(0.65, 12))
schedule = Cloud.schedule(table, ~U[2026-01-01 00:00:00Z], 0, 86400)
```

Pass `schedule: schedule` to `O.evaluate/3`. Supply the packed columns from
`O.columns(model, direction)`. Use gathered passes with elevations 5°–90°.
Exterior interpolation brackets may go down to 1°. At other elevations
below 5°, the budget returns zero service, first mode, outage one and
`domain_limit: true`. Channel diagnostics are nil (packed −1e300).
Each usable window counts such epochs in `domain_limit_samples`. Use
a finer grid or a higher mask when the count matters. Physically impossible
angles still raise. Full diagnostic output evaluates every row. Windows-only evaluation skips distant gaps. The
[year benchmark](../orbital_dynamics/dev/ground_support.exs) demonstrates
the full path. Run `mix run dev/ground_bench.exs 8 365 10` in orbital_dynamics
for eight workers, 365 days and a ten-second step.

### Atmospheric inputs and limits

* Site altitude is metres above sea level. Telescope height is metres
  above the site. The default Hufnagel–Valley 5/7 profile uses 21 m/s and
  1.7e-14 m^(-2/3). For `{:hv, wind, c0, reference}` use RMS m/s or
  `{:ground, speed_m_s}` for the Bufton fit. The reference is `:ground` or
  `:msl` for the height argument of all three terms. Integration stops at
  20 km above the site. Alternatively supply increasing `{height_m, cn2}`
  pairs above the site. The profile is zero outside its support, log-linear
  between positive values and linear on segments touching zero. Use at
  least two points. See [P.1621-2 §5](https://www.itu.int/dms_pubrec/itu-r/rec/p/R-REC-P.1621-2-201507-I%21%21PDF-E.pdf).
* Straight rays cross spherical shells of radius 6,371 km plus altitude.
  The prepared table interpolates in log sine of elevation. No refraction,
  finite-range turbulence weighting or weather download is performed.
  `:standard` extinction integrates Rayleigh and aerosol scattering from
  [P.1622-1 Annex 2](https://www.itu.int/dms_pubrec/itu-r/rec/p/R-REC-P.1622-1-202208-I%21%21PDF-E.pdf)
  for 0.5–4 µm. The Rayleigh cross section is log-linear in wavelength and
  the aerosol coefficient follows a power law between adjacent entries.
  `extinction: {:visibility_km, v}` replaces only the sea-level aerosol
  coefficient with [Kim et al. eq. 9](https://www.ece.mcmaster.ca/~hranilovic/woc/resources/local/spie2000b.pdf),
  using 2% contrast visibility in km. This extrapolates a surface measurement
  with the standard aerosol shape. Use
  `{:depths, reference_m, {molecular, scale_m}, {aerosol, scale_m}}`
  for caller zenith optical depths at a reference altitude with separate
  exponential scale heights. Optional `absorption` adds zenith optical
  depth at the telescope with an 8 km scale height. Use
  `absorption: {depth, scale_m}` to specify another scale height, for
  example 2,000 m for a water-vapour layer. All depths are natural
  log intensity losses. No absorption lines are inferred.
* `fried_m` and `isoplanatic_rad` describe ground coherence. A zero profile
  gives `:infinity` (packed −1). Uplinks use the weak Gaussian launch-pupil law below.
  Downlinks accept `scintillation: :weak` (default),
  `scintillation: {:extended_rytov, :lognormal}` or
  `scintillation: {:extended_rytov, :gamma_gamma}`. At low elevations
  use extended lognormal for a first estimate. Both extended choices
  require a downlink and share the same SI. Comparing the two shapes
  alone misses the [low-elevation SI error](#low-elevation-downlink-margins).
* `rytov_variance` is the point Rytov variance R. The default downlink applies
  a profile-weighted annular pupil filter and a lognormal
  intensity law. It has no saturation mechanism. Only this weak law sets
  `weak_limit` and increments `weak_limit_samples` when R exceeds one.
  For all laws `log_variance` is ln(1 + SI) and `scintillation_index` is
  SI (exponent capped at 709). For gamma-gamma this equivalent log
  variance differs from the variance of log intensity.
* Use ground receiver half-field of view well above wavelength / Fried
  length. For coherent or fibre reception include residual phase loss.
  `phase: {:residual, c}` applies exp(−c(D/r₀)^(5/3)). Typical c values
  from [Noll (1976)](https://doi.org/10.1364/JOSA.66.000207) are 1.0299
  uncorrected, 0.134 after tilt correction, or the residual coefficient
  after correcting J modes. The Maréchal approximation is reliable only
  for small residual variance. The default `:none` omits this loss.
* Uplinks require a Gaussian beam. Its vacuum 1/e² intensity half-angle
  α fixes the 1/e launch amplitude radius W = λ/(πα). Omit the receiver
  phase option. Use `:untracked` for an uncorrected launch,
  `{:precompensated, :tilt}` for beacon tip and tilt, or
  `{:precompensated, :adaptive}` for all beacon phase modes. The last
  two use the full point-ahead angle independently of mechanical tracking.
  They support 0–500 µrad inclusive. Larger separations give zero service,
  unit outage and a domain-limit count like unsupported elevations.
* For precompensation, `gain: :minimum_variance` (default) applies the
  scalar beacon correlation that minimizes piston-free phase variance
  (tilt variance for tilt-only control). This need not maximize peak
  intensity. As correlation vanishes it recovers the untracked beam.
  `gain: :unity` always subtracts the full beacon estimate. At complete
  decorrelation this doubles the corrected modes' variance and can
  give less power than an uncorrected launch. Ground layers can remain
  correlated even many isoplanatic angles off axis.
* Downlink scintillation has unit mean and is independent of pointing. `:mean` uses
  mean power. `{:fade, p}` splits p equally between two random factors
  by the union bound, or assigns all p to the sole random factor. Physical
  outage at detector threshold uses their product regardless of allocation.
  The lognormal calculation has analytic limits for zero jitter and
  centered Gaussian beams. Gamma-gamma preparation convolves the two
  log-gamma densities, tabulates the CDF and allocation quantile versus
  elevation, and integrates exponential log pointing loss for centered
  Gaussian jitter. Other beams or offsets use Rice survival quadrature. Scalar
  `terms` and `terms_db` separate extinction, phase, anisoplanatism,
  short-term spreading, pointing and scintillation allocation. For
  low-elevation outage studies, also vary the scintillation strength
  as in the [10° sensitivity check](#low-elevation-downlink-margins).
  The union bound assumes valid marginal probabilities and cannot
  compensate for a biased atmospheric model.

**Downlink pupil averaging.** The receiver's `obscuration` ε is the ratio
of secondary to primary diameter. It changes collecting area and the spatial
average of intensity. For a layer at slant distance z, let d² = kD²/(4z),
k = 2π/λ and D be the outer diameter. Define F(u) = 2[J₁(u) − εJ₁(εu)] /
[u(1 − ε²)]. Following [Kornilov et al., eqs. 1–3](https://arxiv.org/pdf/2108.07319),
A(d) is the average of F(qd)² with weight q^(−8/3) sin²(q²/2) dq over
positive q. This spectral integral averages the thin-screen irradiance
covariance over pairs of points in the annulus. The normalized point
limit is one. For a wide annulus at fixed ε the factor eventually falls
as D^(−7/3), as in [Kornilov, eqs. 6 and 17](https://arxiv.org/pdf/1207.1569).
A secondary can raise or lower SI depending on pupil size relative to the
Fresnel scale. Its effect on mean power is accounted for separately.

Preparation tabulates A once per downlink. The contribution r of each
profile node to R includes the spherical-shell slant Jacobian and z^(5/6).
The sum of r A(d) gives `aperture_log_variance` for every downlink law
and `log_variance` under `:weak`. Plane-wave illumination assumes the
turbulent layers lie close to the receiver relative to the link range.
For example, at zenith a 10 km layer is 2% of a 500 km path and 0.028%
of a 36,000 km path. Finite range, inner scale and outer scale are omitted.

**Extended downlink model.** We retain the point strengths and scale
dependence of [Cohen et al., eq. 8](https://arxiv.org/pdf/2607.12837).
Applying those scales to the layer filters is an engineering approximation.
With L = 1 + 1.11 R^(6/5) and H = 1 + 0.69 R^(6/5), the outputs are

* `large_scale_log_strength` X = 0.49 L^(−7/6) Σ r A(d/√L)
* `small_scale_log_strength` Y = 0.51 H^(−5/6) Σ r A(d√H)

Their sum is ln(1 + SI) under either extended law. Both strengths are
zero in the weak output. As R tends to zero, X + Y approaches the weak
filtered variance to first order at any diameter. Gamma-gamma multiplies
independent unit-mean gamma variables with shapes 1/expm1(X) and 1/expm1(Y).

**Comparing measurements.** Downlink `scintillation_index` describes
atmospheric fluctuations. `pointing_scintillation_index` is the variance
of beam intensity divided by squared mean under the specified bias and
jitter. For independent factors, `received_scintillation_index` is
(1 + SI_atm)(1 + SI_pointing) − 1. This excludes detector noise. Zero
jitter gives zero pointing SI for a lit receiver. Unavailable moments
return `nil` (packed −1.0e300). Uplink received SI already includes
pointing and speckle, so its separate pointing index is unavailable.

Pointing can modulate the entire pupil together. Compare simultaneous
small and large apertures, and check whether separated receivers show
common fades when their atmospheric speckle has decorrelated. Check
tracking telemetry and image motion alongside power, as in
[Giggenbach et al. (2022)](https://elib.dlr.de/185635/1/Giggenbach-2022-Downlink%20communication%20experiments%20with%20OSIRISv1-DLR_IRS_OCA_CNES-AppliedOptics.pdf).
Match exposure, detector bandwidth and detrending across channels.
Atmospheric fluctuations can move down to frequencies near wind speed
divided by D and overlap tracking motion. A frequency cutoff alone can
remove real scintillation. Distinguish a measured point signal from a
point estimate reconstructed from wind or a turbulence profile.

In [three 26 cm sessions, table 3](https://www.mdpi.com/1999-5903/11/6/131),
measured SI was 0.014–0.018. With the published wind inputs, predictions
were 0.012–0.017 weak and 0.011–0.015 extended. At a lower site,
[simultaneous 40 cm measurements](https://www.nict.go.jp/publication/shuppan/kihou-journal/journalvol59-1_2/journal-vol59no1_2-0503.pdf)
gave pupil-to-point SI ratios near 0.2 and 0.1 at 5° and 30°. Using a
[modified HV scenario](https://elib.dlr.de/115715/1/Scintillation_Loss_in_Optical_LEO_Downlinks-Giggenbach-DLR-IEEE-ICSOS2017_IEEE-copyright-note.pdf)
and ε = 0.30 gives only 0.10 and 0.03 with the extended model.

For weak fluctuations, the first-order pupil-to-point ratio is a
weighted average of layer factors. With turbulence confined to 20 km
above this site, the largest factors occur at the top. At 847 nm and
30° the limit is 0.102, barely above the reported 0.10. At 1550 nm
and 26° it is 0.202. The [pupil-camera traces, figs. 3–4](https://elib.dlr.de/110518/1/Final_SPIE_Publication_copyright_note.pdf)
near 26° suggest roughly 0.04 / 0.12 ≈ 0.33. This exceeds the limit
at face value, although the traces change steeply and give no precise
paired ratio there. A confirmed excess would require revisiting the
profile extent, weak approximation, other fluctuations or measurement
errors. It would not establish pointing as the cause.

The default filter lowers predicted 40 cm SI in these scenarios.
Mean absolute natural-log error rose from 1.80 to 2.13 for the two
847 nm ratios. For the earlier approximate 1550 nm comparison using
pupil SI 0.08 and 0.006 at 26° and 66°, it rose from 1.73 to 1.97.
Those last two values are sensitivity inputs, since the plotted traces
do not reliably support those readings. The old closure's closer
estimates do not demonstrate better agreement with weak theory. The
new default gives 1% fade depths of 3.43 and 1.33 dB at 10° and 20°,
within the [reported ranges](https://elib.dlr.de/191905/1/Analysis_PSI_Fading_Margin_20220825_preprint.pdf)
of 2.4–6.0 and 1.0–2.8 dB.

#### Low-elevation downlink margins

At 10° and 1550 nm, both extended
laws underestimated fluctuations in [plane-wave simulations](dev/wave_optics/README.md#saturation-at-low-elevation).
The development cases below give simulated / modeled SI for a point
and a clear 40 cm receiver. A is pupil SI divided by point SI. The last
columns give lognormal fade depths below mean power for the **pupil**.

| Profile | Point SI | Pupil SI | A | 1% depth from model | 1% depth from wave SI | Extra reserve |
|---|---:|---:|---:|---:|---:|---:|
| Sea-level HV 5/7 (R = 1.54) | 1.77 / 0.887 | 0.220 / 0.131 | 0.124 / 0.147 | 3.81 dB | 4.93 dB | 1.12 dB |
| Strong ground layer (R = 5.04) | 3.13 / 1.205 | 0.206 / 0.0444 | 0.066 / 0.037 | 2.20 dB | 4.78 dB | 2.58 dB |

The tables retain the original estimates. With a 4.096 m window
(768 paired draws), the strong case gave point SI of 3.00 and clear
40 cm SI of 0.202, for 2.53 dB of extra reserve instead of 2.58 dB.

For HV the high modeled A partly offsets the point error. For the
seven-layer strong profile the model also averages away too much
power variation. Its lowest layer has vertical integrated Cn² of
1.73 × 10⁻¹¹ m^(1/3) at 198 m. These comparisons use the same discrete
slant paths for the wave and analytical calculations. Fluctuations
from separated layers compound. The uniform-path point formula and
a tested single-screen alternative both underestimate that effect.

Separate checks at 8–12° used new seeds and profiles or elevations.
The 10° cases use seven layers with half the strong ground strength
at 1550 nm, or the weaker ground profile at 850 nm. The last column
again applies to the clear 40 cm pupil.

| Profile | R | Point SI, wave / model | Pupil SI, wave / model | Extra 1% reserve |
|---|---:|---:|---:|---:|
| HV 8°, 1550 nm | 2.31 | 2.632 / 1.034 | 0.326 / 0.161 | 1.74 dB |
| HV 12°, 1550 nm | 1.11 | 1.236 / 0.750 | 0.150 / 0.102 | 0.72 dB |
| Half strength 10°, 1550 nm | 3.02 | 3.100 / 1.110 | 0.211 / 0.0698 | 2.07 dB |
| Weaker ground 10°, 850 nm | 2.98 | 3.135 / 1.107 | 0.199 / 0.102 | 1.34 dB |

Across these cases (8–12°, R ≈ 1.1–5.0, 40 cm clear pupil, 850 and
1550 nm), the extra 1% reserve ranged from 0.72 to 2.58 dB. It generally
grew with R, but the profile and wavelength also varied. These examples
do not quantify the reserve below 8° or for other pupils.

To stress-test a similar link, increase the required margin by the
last column for the stated case and recompute service. The calculation
uses v = ln(1 + SI) and depth 10[v/2 − Φ⁻¹(p)√v]/ln(10) dB with
p = 0.01 allocated entirely to atmospheric fading. For split allocations
use the atmospheric share of p. These are sensitivity examples under a
common lognormal assumption. They establish neither a measured outage
tail nor a general reserve for other sites, pupils or fade laws.
Validate critical margins with site data.

#### Uplink model and diagnostics

The phase-only, far-field approximation
uses Kolmogorov screens with infinite outer scale and a beacon at infinity.
For pupil baseline ρ and layer displacement s = slant distance × point-ahead
angle, each layer contributes D(r) = 2.91 k² Cn² ds |r|^(5/3), k = 2π/λ.
Following the [anisoplanatic transfer function](https://arxiv.org/abs/astro-ph/0603170),
full correction at gain g gives residual structure
(1+g²)D(ρ) − g[D(ρ+s)+D(ρ−s)−2D(s)]. The on-axis long-exposure power
relative to vacuum is the normalized Gaussian average of exp(−½ ΣD_res)
over ρ with per-axis variance W². The untracked beam uses g = 0.
This recovers [Fried's small-angle law](https://opg.optica.org/josa/abstract.cfm?uri=josa-72-1-52)
at leading order. Preparation convolves the profile with dimensionless
kernels on log separation and tabulates results versus log sine of elevation
and log point-ahead angle, with a separate zero-angle limit.

The Gaussian-amplitude least-squares tilt equals the weighted mean phase
gradient by integration by parts. Its per-axis variance is
2.03222 M₀ W^(−1/3), with M₀ the slant integral of Cn². For
x = |s|²/(2W²), the trace correlation is the profile average of the
confluent hypergeometric function M(1/6,1,−x). The piston-free correlation
uses M(−5/6,1,−x) − x^(5/6)/Γ(11/6). These follow from the Gaussian
average of |ρ+s|^(5/3) and its Laplacian. The pointing azimuth is unknown,
so both axes use half the trace. Tilt-only control removes the Gaussian least-squares plane before
forming the short-exposure beam. For the residual phase ψ, its projected
coherent fraction is (∫w exp(−Var(ψ)/2))² with normalized launch amplitude w.
The peak is the average of exp(−Var(ψ(x)−ψ(y))/2) over independent pupil
points x and y. The halo carries the difference between peak and coherent
fraction at boresight. Independent Gaussian jitter on this beam does not
exactly recover the untracked peak. For continuity at zero gain, the model
interpolates the core fraction and halo inverse squared width toward their
untracked values by the fraction of tilt variance remaining, capped at one.
This interpolation is an approximation.

* `core_fraction` is the short-exposure energy in the vacuum-width core,
  estimated for untracked and adaptive beams by exp(−higher-order
  residual variance). The remaining energy
  forms a Gaussian of half-angle `halo_rad`. For untracked and adaptive
  beams its width matches the integrated peak after tilt averaging. The partition bounds tilt and core
  energy if needed to keep the halo nonnegative. Both components see the
  same Rice pointing offset. `residual_tilt_rad` is per-axis RMS before
  mechanical jitter. `correction_gain` and `correlation` describe the
  selected correction and are zero for untracked launches.
* `short_rad` and `long_rad` are peak-equivalent Gaussian radii before
  and after atmospheric tilt averaging. `long_m` is the latter at range.
  The short-exposure peak factor appears once in `terms`, under
  `anisoplanatic` for corrected beams or `spreading` for untracked beams.
* Uplink `regime` is `:vacuum` for zero phase residual, `:core` or
  `:halo` when that component supplies at least 80% of the long-exposure
  peak, and `:mixed` otherwise. Packed codes are 0 vacuum, 1 core, 2 mixed,
  3 halo. Windows count each in the corresponding `*_samples` field.
* `near_field` and `near_field_samples` warn when πW²/λ exceeds a tenth
  of the link range. `weak_limit` also warns of unreliable beacon
  performance when point Rytov variance exceeds one. Neither warning
  bounds the error in a fade estimate. The model omits inter-layer
  diffraction, servo and fitting errors, and saturation of log amplitude.

**Uplink fade distribution.** A point receiver samples a coherent field
plus diffuse speckle. At squared offset t = 2(β/α)², the coherent intensity
is A = c exp(−t) and the mean diffuse intensity is B = (1−c)h exp(−ht),
with c = `core_fraction` and h = (α/`halo_rad`)². The two Gaussian profiles
integrate to c and 1−c in these units. Both see the same offset β, which
combines residual tilt and mechanical jitter in quadrature and includes
the fixed pointing bias. Residual tilt is counted once.

Following the [lognormal-Rician model of Churnside and Clifford](https://doi.org/10.1364/JOSAA.4.001923),
intensity relative to vacuum is Y times |√A + n|². The circular complex
Gaussian n has mean zero and E|n|² = B. The conditional mean is A+B.
The phase factor becomes exponential for a pure halo and deterministic
for a pure core. At high correction the central speckle need not be
circular Gaussian, as discussed by [Soummer and Ferrari](https://arxiv.org/abs/0706.1718).
This matters most for the partially corrected tip/tilt beam.
For partial correction, the assumption that tilt is independent of the
remaining phase can also make deep fades look less severe. See the
[outage checks](#uplink-outage-reliability) below before using a lower
percentile as a design limit.

The independent unit-mean lognormal Y represents fluctuations of the
Gaussian-weighted reciprocal amplitude. See [Canuet, §3.3](https://www.tesa.prd.fr/documents/26/lcanuet_phd_dissertationv0.pdf)
for the related separation of aperture scintillation and residual phase
in single-mode coupling. Each layer contributes its point Rytov variance
times [Re((u+i)⁵ᐟ⁶) − u⁵ᐟ⁶] / cos(5π/12), where u = kW²/(2z), k = 2π/λ
and z is slant distance. This integrates the weak Fresnel spectrum with
the Gaussian pupil filter exp(−κ²W²/2). The sum v is `aperture_log_variance`,
the variance of ln Y. Uplink `scintillation_index` includes pointing and
speckle. Its second moment before normalization is exp(v) times the
pointing average of A² + 4AB + 2B². The `:vacuum` phase regime can still
have amplitude fluctuations.

For uplinks, `:mean` uses the pointing average of A+B. With `{:fade, p}`
the pointing term stays at its mean and `scintillation_allocation` is the
joint lower p quantile divided by that mean. Detector outage evaluates
the same distribution at the threshold. When tracking removes the full
point-ahead angle, the kernel caches CDFs and quantiles for the model's
fixed bias on the elevation and point-ahead grid. Each cell uses 48 bytes
plus at most 352 single-precision probabilities (1,408 bytes). With every
cell populated the corrected model's 49 × 129 grid uses at most 9.46 MB
including beams and aperture variances on a 64-bit build, excluding
allocator overhead and temporary integration buffers. With incomplete
compensation the kernel also caches along the varying pointing error.
Separate grids on either side of a fixed offset or tracking limit keep
interpolation from crossing a change in slope. Including these grids
raises the conservative storage bound to 28.4 MB per corrected model.

Reuse the prepared model across passes. In a 41-row packed pass with
two detectors, full tracking and a 1% reserve, centered 12 and 24.5 cm
launches took 171–474 µs/row on first use and 409–854 ns/row on repeats
across untracked, tilt and adaptive modes. At 3.3 cm with 2 µrad fixed
bias the corresponding ranges were 43–58 µs and 501–757 ns per row.
Leaving the same 2 µrad error by compensating 43 of 45 µrad took
57–337 µs/row on first use and 532–1,145 ns/row on repeats. Very
narrow transitions, offsets above √2 times the divergence and reserve
probabilities below 0.0001 still require direct integration, which can
take milliseconds per row.
These timings illustrate the cost on one machine.

**Uplink use limits.** Use the mean for initial comparisons. Check
availability separately when the launch radius exceeds the Fried length.
The [offline wave-optics reference](dev/wave_optics/README.md) compares
a 1550 nm Gaussian launch at 30° elevation and W = 24.5 cm with the
[seven-layer profiles of Osborn et al.](https://doi.org/10.1364/OE.413013).
With full correction at 48.5 µrad the weak-profile mean losses relative
to focused vacuum are 4.75 dB here, about 4.7 dB in the reference and
about 2 dB in the published figure. In the strong profile the reference
gives about 0.5 dB more power than the phase-only calculation at this
offset, but about 0.7 dB less with a coincident beacon. A single
margin adjustment cannot represent both effects.

#### Uplink outage reliability

These lower 1% power levels are in dB
relative to each model's own mean for W = 24.5 cm, zero mechanical
jitter and unity gain. Rank intervals use order statistics 8 and 24
from 1,536 draws, holding the sample mean fixed. With a coincident
beacon the phase-only mean is optimistic by 0.21 dB in the weak profile
and 0.69 dB in the strong profile. Add that bias when comparing absolute
power levels.

|Profile and control|Library|Wave estimate|Approximate 95% rank interval|
|---|---:|---:|---:|
|Weak, untracked|−23.57|−23.58|−27.07 to −22.25|
|Weak, tip/tilt|−18.66|−17.02|−20.82 to −15.21|
|Weak, full|−14.33|−16.38|−20.47 to −15.07|
|Strong, untracked|−21.05|−22.57|−27.32 to −20.36|
|Strong, tip/tilt|−20.00|−21.40|−25.39 to −19.46|
|Strong, full|−16.48|−14.70|−17.90 to −13.28|
|Strong, coincident full|−0.75|−0.73|−0.84 to −0.68|

Across ten launch radii from 2.5 to 24.5 cm in both 30° profiles, 78
of 80 development cases fell within the 1% rank interval plus a 1 dB
engineering allowance. The two misses overestimated the lower percentile
by 2.54 dB for weak full correction at 22 cm and 2.50 dB for strong
tip/tilt at 2.5 cm. The allowance is a comparison criterion. It provides
no guarantee of availability on a particular path.

The independent checks used 4.5, 7, 17 and 24.5 cm launches. The strong
45° and HV 5/7 30° profiles used 16,384 draws each. HV 5/7 at 20°, a
single 9 km layer at 43.5°, the weak profile at 850 nm and a GEO geometry
used 4,096 each. The table counts results inside the 95% binomial rank
interval plus 1 dB at 1% or 2 dB at 0.1%. Only the two large ensembles
resolve the latter tail. Adaptive correction used unity gain.

|Control|1%|0.1%|
|---|---:|---:|
|Untracked|23/24|8/8|
|Tip/tilt, unity|22/24|7/8|
|Tip/tilt, minimum variance|22/24|7/8|
|Adaptive, offset beacon|21/24|7/8|
|Adaptive, coincident beacon|24/24|8/8|

**All misses in those checks were optimistic.** At strong 45° both tilt
gains and offset adaptive correction passed only two of four widths at
1%, below the three-of-four target. Offset adaptive correction
at GEO and 24.5 cm also overestimated 1% power by 2.00 dB, and the
untracked 17 cm case at HV 30° by 1.48 dB. In a separate weak zenith
replication, 17/20 passed at 1%, including only 2/4 with minimum-variance
tilt. Outside the weak domain the weak-profile 10° comparison passed
37/40, with errors as large as 4.52 dB among the three misses. The two
partial-correction misses there had `core_fraction` of 0.69 and 0.84.

**How much extra margin?** Two further strong 45° runs used 16,384
draws each at 1550 nm, Rytov variance 0.38, 48.5 µrad point ahead and
zero mechanical jitter. Each passed 15/20 checks at 1% and 14/20 at
0.1%. All 20 scintillation indices agreed within a factor of 1.5 in both
runs. The table shows how far the library **overestimated** power in the
second run, in dB relative to each distribution’s own mean. Parentheses
give 95% binomial rank intervals for the error with the sample mean fixed.
The 0.1% estimate uses only the 17th lowest draw.

|Control|W (cm)|`core_fraction`|1% error (dB)|0.1% error (dB)|
|---|---:|---:|---:|---:|
|Tilt, unity|4.5|0.44|1.88 (1.63–2.22)|4.02 (3.35–4.55)|
|Tilt, minimum variance|4.5|0.44|2.03 (1.68–2.26)|4.03 (3.48–4.61)|
|Tilt, unity|7|0.20|2.28 (1.81–2.98)|3.71 (2.03–5.84)|
|Tilt, minimum variance|7|0.20|2.32 (1.79–3.09)|3.39 (2.33–5.87)|
|Adaptive, offset beacon|17|0.47|1.11 (0.73–1.61)|4.28 (2.67–6.14)|
|Adaptive, offset beacon|24.5|0.40|2.12 (1.56–2.59)|6.26 (3.93–9.83)|

For tilt control at either gain or adaptive correction with an offset
beacon, check the budget when coherent and diffuse power compete.
Across the development, independent and replication runs within the weak
propagation domain, partial-correction misses spanned `core_fraction`
values of about **0.20 to 0.67**, even at low Rytov variance. These
observations do not establish a safe cutoff. The largest overestimates
were 2.54 dB at 1% and 6.26 dB at 0.1%. For the 24.5 cm offset adaptive
case the first replication gave 5.58 dB at 0.1% (3.65–8.01 dB).

For similar cases, test the link budget with **3 dB less power at 1%
and 7 dB less at 0.1%**. Account for mean bias separately. These rounded
margins are sensitivity checks. The rank intervals show why they cannot
guarantee a target outage probability. Verify critical designs with
propagation simulations for the actual pupil, atmosphere and controller.

[Paired phase experiments](dev/wave_optics/README.md#what-changes-the-lower-tail)
found deep fades even without amplitude scintillation. At both tilt gains,
removing defocus and astigmatism substantially reduced fading. For offset
adaptive correction, exchanging residual tilt between independent draws
preserved its distribution but weakened the fades. The same dependence
appeared with direct Gaussian sampling of the Kolmogorov phase covariance,
without randomized screen frequencies. The model treats tilt
as independent of the remaining field. A trial that retained tilt and
quadratic phase exactly but modeled the remaining field as independent
circular Gaussian speckle underestimated fading even more in these cases.

A [Gaussian conditioning experiment](dev/wave_optics/README.md#conditioning-on-low-order-phase)
retained that dependence through cubic modes for tilt control and
quadratic modes for adaptive correction. Allowing the real and imaginary
field fluctuations to have different variances and to be correlated
reproduced the direct Gaussian phase estimates to about 0.3 dB at 1% and
0.1% in six sensitive cases. Preparing a single
elevation and point-ahead cell took 29–35 ms in a prototype with 64 pupil
interpolation nodes and 4,096 low-order samples. Even with the projected
covariance matrices supplied, the remaining work took 6–7 ms per cell.
For comparison, the library filled 217 cached curves in about 4 ms on
the same machine. Coarser rules lost accuracy at 0.1%. A shortcut that
assumed independent residual tilt underestimated the scintillation index
by 12% at 200 µrad point ahead. Neither trial advanced to wave validation.
The library retains the joint lognormal–Rician law and its margin
limitations.

#### Varying sky background

For a varying detector-plane sky contribution declare `background_max_w`
in the channel and supply `:background_w` separately from the geometry.
It adds to constant and in-field body background. For example, with a
1.50 µm receiver, request `:sun_elevation_rad` and use a caller day/night
rule. The daytime radiance below is the normal sunshine example in
P.1621-2 Table 1, in W/(m² µm sr). Equation 1 uses the full angular width.

```elixir
area = :math.pi() * rx.diameter_m ** 2 * (1 - rx.obscuration ** 2) / 4
omega = :math.pi() * (2 * rx.fov_rad) ** 2 / 4
throughput = Enum.product(Map.values(rx.efficiencies))
background = for <<sun::float-native <- scan.columns.sun_elevation_rad>>, into: <<>> do
  radiance = if sun > 0, do: 6.0, else: 0.0
  power = radiance * area * omega * (rx.filter_nm / 1000) * throughput
  <<power::float-native>>
end
Map.put(scan.columns, :background_w, background)
```

### Cloud-free line of sight

`Cloud.table/1` accepts twelve monthly probabilities or twelve rows with
24 UTC hours each. `Cloud.at/2` looks up a UTC DateTime. Schedules are
ordered half-open `{start_s, end_s, p}` intervals from a declared UTC
origin, using civil seconds without leap seconds. Gaps block service.
A 0/1 schedule can describe observations. Nominal segments and supported
bits stay clear-sky. Expected time and bits integrate probability times
clear-air success over exact overlaps, interpolating success inside a cell.

`Cloud.diversity([{0.4, [0.6, 0.7]}, {0, [0.8]}])` gives the probability
of at least one clear site. Regions are independent. Within a region,
sites share a uniform draw with probability w and otherwise draw
independently. The mixing weight differs from Pearson correlation.
Covariance is w(min(p,q) − pq), so estimate w as covariance divided by
min(p,q) − pq when positive. Use a common regional fit in [0,1].
This model excludes negative dependence and temporal persistence.
