# 1. Core Astrodynamics Foundations

- `implemented`: `StateVector` with kilometers and kilometers per second;
  `Epoch` with whole J2000 seconds and an integer femtosecond fraction in
  TAI, UTC, TT, GPS, UT1, TCG, TDB or TCB, exact interval arithmetic and
  lossless JSON and CCSDS calendar round trips for representable instants;
  `Frame.earth_inertial_j2000/0`; `CentralBody.earth/0`; explicit
  central-body radius, `mu_km3_s2`, and J2 metadata;
  `Orbital.Foundation.OrbitElements` converts Cartesian states into two-body
  osculating classical elements and reconstructs Cartesian `StateVector`
  values from classical elements when callers provide explicit epoch/frame
  context, with explicit singular-angle fields, two-body assumption metadata,
  frame-center checks, and capability labels;
  result-artifact trajectory summaries expose propagation capability labels
  (`propagation_backend`, `force_model`, `numerical_method`,
  `validation_level`, and `model_limits`) directly on each row, and event rows
  for access, eclipse, target visibility, and ground-track outputs expose
  detector capability labels (`event_detector`, `event_model`,
  `validation_level`, timing policy, interpolation/refinement labels, and
  `model_limits`) directly on each numerical product row;
  `Orbital.Foundation.Units` exposes an executable suffix-based units policy for
  public structs, manifests, and artifacts; `Orbital.Foundation.Frame` exposes
  explicit frame compatibility helpers and scenarios reject initial states whose
  frame center does not match the central body;
  `Orbital.Astro.FrameTransform` handles positions and velocities between
  Earth, Moon, Sun, Earth–Moon barycentre and solar-system barycentre.
  The [frame graph](../../../packages/orbital_astro/README.md#lunar-and-barycentric-frames)
  composes rotations, angular velocity transport and geometric SPK translations.
  Moon-fixed axes include principal axes, mean Earth and the IAU 2009 model.
  Earth–Moon rotating coordinates support three origins. The barycentric
  option also supports constant characteristic units.
  The public state transform checks round trips against absolute floors
  of 1e-9 km and 1e-12 km/s or 1e-12 times the realized scale, whichever
  is larger. The velocity scale includes angular-rate transport.
  A separate IERS CIO-based path transforms GCRF or EME2000 states to and from ITRF
  with explicit UT1−UTC, polar motion, celestial pole offsets and length of day.
  It supports all eight epoch scales within the UTC conversion coverage. The fixed
  GCRF/EME2000 bias also works independently. Velocity includes Earth spin, celestial and terrestrial pole
  rates and both locators. Daily products support ocean-tide and libration corrections. The exact and interpolated paths share the same state transform.
  The capability catalog lists supported frame pairs and time scales across the facade.
  Its `paths` map describes the geometric graph, IERS CIO and frame-bias models
  with their individual limits and validation levels.
  See the [Earth orientation API](../../../packages/orbital_astro/README.md#earth-orientation).
- `partial`: units and validation are enforced in constructors but not through a
  full units system. Ground geometry consumers still use their existing rotation models.
- `near-term`: broaden accuracy labels to any remaining numerical products that
  do not yet expose capability metadata.
- `later`: additional reference frames, EOP provider integration, covariance/state uncertainty primitives, and broader
  central-body catalogs.
- `out of scope`: flight-certified navigation, operational orbit determination,
  and authoritative Earth orientation distribution.
