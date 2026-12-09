# Run from orbital_conjunction to regenerate the registered screening example.
alias Orbital.Conjunction.Screening
alias Orbital.Foundation.Epoch

cases = File.read!("test/fixtures/cara/messages.json.gz") |> :zlib.gunzip() |> JSON.decode!()
{name, bytes} = Enum.min(cases)
fields = File.read!("test/fixtures/example_screening_policy.json") |> JSON.decode!()
{:ok, policy} = Screening.Policy.parse(fields)
{:ok, epoch} = Orbital.Ccsds.Epoch.to_epoch("2023-06-01T00:00:00", "UTC")

{:ok, run} =
  Screening.run([{name <> ".cdm", bytes}], policy,
    source: "NASA CARA reference cases",
    analysis_epoch: Epoch.convert!(epoch, :tai)
  )

{:ok, _} = Screening.ReportSpec.validate(run.report)

File.write!("../orbital_fixtures/study_results/conjunction_screening_report_v1.json", [
  JSON.encode!(run.report),
  "\n"
])
