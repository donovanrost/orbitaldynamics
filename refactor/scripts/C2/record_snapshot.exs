# Records the OLD validator's outcomes over a spec's equivalence corpus, so the old code can be
# deleted and the spec compared against the snapshot from then on.
#
#   cd packages/orbital_dynamics
#   mix run ../../refactor/scripts/C2/record_snapshot.exs \
#       <contract> <SpecModule> <git-rev> <path-of-old-contract-module-at-rev> <OldModule>
#
# The old module is restored from git, renamed to `Legacy.<Name>` so it can coexist with the
# spec, and driven through `Artifact.Contract.validate/3`. Base artifacts are every map under
# study_results/ for which `Equivalence.matches?/2` (or the matcher registered below) is true.
# Writes test/fixtures/equivalence/<contract>.json. See refactor/SPEC_GUIDE.md.
alias Orbital.Artifact.Spec.Equivalence

[name, spec_name, rev, path, old_name] = System.argv()
spec = Module.concat([spec_name])
root = Path.expand("../../..", __DIR__)

{source, 0} = System.cmd("git", ["show", "#{rev}:#{path}"], cd: root)
legacy = "Legacy." <> List.last(String.split(old_name, "."))
source |> then(&Regex.replace(~r/#{Regex.escape(old_name)}\b/, &1, legacy)) |> Code.compile_string()

matchers = %{
  "campaign_plan.v1" =>
    &(is_map(&1) and &1["planner"] == "campaign_planner.v1" and is_list(&1["ranked_timelines"]))
}

matcher = Map.get(matchers, name, &Equivalence.matches?(&1, spec))
artifacts = Equivalence.find_artifacts("study_results", matcher)
corpus = Equivalence.corpus(spec, artifacts)
out = "test/fixtures/equivalence/#{name}.json"

Equivalence.write_snapshot!(
  out,
  corpus,
  Equivalence.contract_issues(Module.concat([legacy]), name)
)

IO.puts(
  "#{name}: #{length(artifacts)} base artifacts, #{length(corpus)} corpus entries -> #{out}"
)
