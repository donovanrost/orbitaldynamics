ExUnit.start(exclude: [:integration])

Code.require_file("../../orbital_fixtures/standard_suites/verify.exs", __DIR__)

Orbital.Fixtures.Verify.collections!(
  ~w(truth.foundation standard_suite.frames standard_suite.geodetic standard_suite.erfa)
)
