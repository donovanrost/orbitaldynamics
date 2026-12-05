# Records the OLD validator's outcomes over a spec's equivalence corpus (C5c variant of
# refactor/scripts/C2/record_snapshot.exs, post-R1 names).
#
#   cd packages/orbital_dynamics
#   mix run ../../refactor/scripts/C5c/record_snapshot.exs <contract> <SpecModule> <registry-file>
#
# <registry-file> is the basename of the old registry contract module under
# lib/orbital_dynamics/contracts/ (restored from git rev 861a71cbb, the C5 start). The module is
# renamed to Legacy.<Name> so it can coexist with the spec and driven through
# Artifact.Contract.validate/3. Writes test/fixtures/equivalence/<contract>.json.
alias Orbital.Artifact.Spec.Equivalence

[name, spec_name, file] = System.argv()
spec = Module.concat([spec_name])
root = Path.expand("../../..", __DIR__)
rev = "861a71cbb"
path =
  if String.starts_with?(file, "packages/"),
    do: file,
    else: "packages/orbital_dynamics/lib/orbital_dynamics/contracts/#{file}"

{source, 0} = System.cmd("git", ["show", "#{rev}:#{path}"], cd: root)
[_, old_name] = Regex.run(~r/defmodule ([\w.]+) do/, source)
legacy = "Legacy." <> List.last(String.split(old_name, "."))
source
|> then(&Regex.replace(~r/#{Regex.escape(old_name)}(?![A-Za-z0-9_])/, &1, legacy))
|> Code.compile_string()

base_file = "test/fixtures/equivalence/#{name}.base.json"

artifacts =
  if File.exists?(base_file) do
    # No (valid) instance in study_results: the base artifacts are checked in.
    base_file |> File.read!() |> JSON.decode!()
  else
    Equivalence.find_artifacts("study_results", &Equivalence.matches?(&1, spec))
  end

corpus = Equivalence.corpus(spec, artifacts)
out = "test/fixtures/equivalence/#{name}.json"

Equivalence.write_snapshot!(
  out,
  corpus,
  Equivalence.contract_issues(Module.concat([legacy]), name)
)

IO.puts("#{name}: #{length(artifacts)} base artifacts, #{length(corpus)} corpus entries -> #{out}")
