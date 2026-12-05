# Quick equivalence check for one artifact (what operator_review_equivalence_test.exs does):
#   cd packages/orbital_dynamics && mix run ../../refactor/scripts/C5g/check_one.exs <name.v1> <SpecModule>
alias Orbital.Artifact.Spec.Equivalence
[name, spec_name] = System.argv()
spec = Module.concat([spec_name])
artifacts = Equivalence.find_artifacts("study_results", &Equivalence.matches?(&1, spec))
corpus = Equivalence.corpus(spec, artifacts)
new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
old = Equivalence.read_snapshot!("test/fixtures/equivalence/#{name}.json")
report = Equivalence.compare(old, new, allow: [{:new_stricter, ~r/^(?!base:)/}])
IO.puts("#{name}: total=#{report.total} agree=#{report.agree} unexpected=#{length(report.unexpected)}")
for u <- Enum.take(report.unexpected, 8), do: IO.inspect(u, limit: 12, printable_limit: 300)
