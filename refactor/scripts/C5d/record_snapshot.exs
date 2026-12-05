# C5d variant of refactor/scripts/C2/record_snapshot.exs.
#
#   cd packages/orbital_dynamics
#   mix run ../../refactor/scripts/C5d/record_snapshot.exs \
#       <contract> <SpecModule> <git-rev> <path-of-old-contract-module-at-rev> <OldModule>
#
# Differences: base artifacts are study_results plus the orbital_planning fixture dir
# (real traces built by extract_trace_fixture.exs); the sampled base artifacts of the corpus are
# stored in orbital_planning's test/fixtures/study_results/resource_artifacts.json (one list per
# contract) so the moved test needs no top-package files; the snapshot is written to
# orbital_planning's test/fixtures/equivalence/.
alias Orbital.Artifact.Spec.Equivalence

[name, spec_name, rev, path, old_name] = System.argv()
spec = Module.concat([spec_name])
root = Path.expand("../../..", __DIR__)
planning = Path.join(root, "packages/orbital_planning/test/fixtures")

{source, 0} = System.cmd("git", ["show", "#{rev}:#{path}"], cd: root)
legacy = "Legacy." <> List.last(String.split(old_name, "."))

source
|> then(&Regex.replace(~r/#{Regex.escape(old_name)}\b/, &1, legacy))
|> Code.compile_string()

matcher = &Equivalence.matches?(&1, spec)

artifacts =
  Equivalence.find_artifacts("study_results", matcher) ++
    Equivalence.find_artifacts(Path.join(planning, "study_results"), matcher)

corpus = Equivalence.corpus(spec, Enum.uniq(artifacts))
bases = for {"base:" <> _, artifact} <- corpus, do: artifact

bases_file = Path.join(planning, "study_results/resource_artifacts.json")
File.mkdir_p!(Path.dirname(bases_file))

existing =
  case File.read(bases_file) do
    {:ok, text} -> JSON.decode!(text)
    _ -> %{}
  end

File.write!(bases_file, JSON.encode!(Map.put(existing, name, bases)))

out = Path.join(planning, "equivalence/#{name}.json")

Equivalence.write_snapshot!(
  out,
  corpus,
  Equivalence.contract_issues(Module.concat([legacy]), name)
)

IO.puts("#{name}: #{length(bases)} base artifacts, #{length(corpus)} corpus entries -> #{out}")
