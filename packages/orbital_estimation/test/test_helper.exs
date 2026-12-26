ExUnit.start(exclude: [:integration])

Code.require_file("../../orbital_fixtures/standard_suites/verify.exs", __DIR__)

Orbital.Fixtures.Verify.collections!(
  ~w(truth.orekit.batch_pv truth.orekit.sequential truth.orekit.station_measurements truth.orekit.tracking_paths truth.orekit.unscented truth.orekit.itrf_eop_mission_baseline)
)
