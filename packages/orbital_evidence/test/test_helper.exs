ExUnit.start(exclude: [:integration])

Code.require_file("../../orbital_fixtures/standard_suites/verify.exs", __DIR__)

Orbital.Fixtures.Verify.collections!(
  ~w(truth.orekit.batch_pv truth.orekit.covariance truth.orekit.de440 truth.orekit.gravity_field truth.orekit.msis truth.orekit.scheduled_burns truth.orekit.sequential truth.orekit.srp truth.orekit.station_measurements truth.orekit.tracking_paths truth.orekit.station_motion truth.orekit.tidal_gravity truth.orekit.third_body truth.orekit.unscented)
)
