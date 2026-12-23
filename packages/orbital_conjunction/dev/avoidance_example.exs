Code.require_file("avoidance_fixture.exs", __DIR__)
alias Orbital.Conjunction.Avoidance
{:ok, report} = Avoidance.run(AvoidanceFixture.input())
{:ok, _} = Avoidance.ReportSpec.validate(report)

File.write!("../orbital_fixtures/study_results/avoidance_trade_report_v1.json", [
  JSON.encode!(report),
  "\n"
])
