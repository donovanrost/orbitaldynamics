ExUnit.start(exclude: [:integration])

Code.require_file("../../orbital_fixtures/standard_suites/verify.exs", __DIR__)
Orbital.Fixtures.Verify.collections!(~w(truth.ccsds.adm truth.ccsds.cdm truth.ccsds.exchange))
