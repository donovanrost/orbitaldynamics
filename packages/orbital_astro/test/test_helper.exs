ExUnit.start(exclude: [:integration])

Code.require_file("../../orbital_fixtures/standard_suites/verify.exs", __DIR__)

Orbital.Fixtures.Verify.collections!(
  ~w(truth.aida truth.iers_subdaily truth.cislunar truth.de440s truth.de440t truth.earth_orientation truth.geodetic_sites truth.surface_caps truth.third_body standard_suite.frames truth.orekit.de440 truth.orekit.scheduled_burns truth.orekit.station_motion truth.orekit.tidal_gravity)
)
