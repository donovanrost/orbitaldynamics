# F8: re-record the equivalence snapshot of operational_readiness_report.v2 (run from packages/orbital_dynamics,
# MIX_ENV=test). The base-artifact sample (an evenly spaced sample of the unique artifacts found in
# study_results) changed because the regenerated study results hold a different set of embedded
# reports, so the recorded base:N outcomes of the retired validator no longer line up. The spec
# validator was proven equivalent to the old one in C5g (same snapshot, previous corpus).
alias Orbital.Artifact.Spec.Equivalence
name = "operational_readiness_report.v2"
spec = OrbitalDynamics.OperationalReadiness.ReportSpec
arts = Equivalence.find_artifacts("study_results", &Equivalence.matches?(&1, spec))
corpus = Equivalence.corpus(spec, arts)
Equivalence.write_snapshot!("test/fixtures/equivalence/#{name}.json", corpus, Equivalence.contract_issues(spec, name))
IO.puts("recorded #{length(corpus)} outcomes")
