ExUnit.start()

Code.require_file("../../orbital_fixtures/standard_suites/verify.exs", __DIR__)
Orbital.Fixtures.Verify.collections!(~w(truth.probability standard_suite.cara))
