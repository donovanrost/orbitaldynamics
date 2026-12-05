# Records the OLD validator's outcomes for one contract and compares the spec against them.
#
#   cd packages/orbital_dynamics
#   mix run ../../refactor/scripts/C5a/record.exs <contract> <SpecModule> <path-of-old-module-at-rev> \
#       <OldModule> <out-package-dir> [write]
#
# The old module is restored from git (REV env, default the C5a bootstrap commit) and renamed to
# `Legacy.<Name>`. Base artifacts: every map under study_results/ matching the spec (or the
# contract). With `write`, writes <out>/test/fixtures/equivalence/<contract>.json (outcomes) and
# <contract>.artifacts.json (the sampled base artifacts, so lower packages can replay the corpus).
alias Orbital.Artifact.Spec.Equivalence

[name, spec_name, path, old_name, out | rest] = System.argv()
spec = Module.concat([spec_name])
root = Path.expand("../../..", __DIR__)
rev = System.get_env("REV", "861a71cbb")

# The old module (and, through EXTRA_LEGACY="path:Module,...", the modules it calls that this node
# has since changed) is restored from git at REV and renamed to Legacy.<Name>.
legacy = "Legacy." <> List.last(String.split(old_name, "."))

extras =
  "EXTRA_LEGACY"
  |> System.get_env("")
  |> String.split(",", trim: true)
  |> Enum.map(&String.split(&1, ":"))

restored =
  for [mod_path, mod_name] <- [[path, old_name] | extras] do
    {src, 0} = System.cmd("git", ["show", "#{rev}:#{mod_path}"], cd: root)
    {src, mod_name, "Legacy." <> List.last(String.split(mod_name, "."))}
  end

for {src, _name, _legacy_name} <- restored do
  restored
  |> Enum.reduce(src, fn {_s, from, to}, acc ->
    Regex.replace(~r/\b#{Regex.escape(from)}\b/, acc, to)
  end)
  |> Code.compile_string()
end

required = for %{required: true, name: field} <- spec.__spec__().fields, do: field

# A real artifact carries most of the required fields; contract listings (registry rows) do not.
matcher = fn m ->
  case m do
    %{"schema_contract" => ^name} ->
      Enum.count(required, &Map.has_key?(m, &1)) * 2 >= length(required)

    %{"schema_contract" => _other} ->
      false

    _no_contract ->
      Equivalence.matches?(m, spec) and
        Enum.count(required, &Map.has_key?(m, &1)) * 2 >= length(required)
  end
end
raw? = System.get_env("RAW") == "1"
found =
  case System.get_env("BASES_EXS") do
    nil -> Equivalence.find_artifacts("study_results", matcher)
    file ->
      built = file |> Code.eval_file() |> elem(0)

      if raw?,
        do: built,
        else: built |> Orbital.Artifact.Encoding.stringify_keys() |> JSON.encode!() |> JSON.decode!()
  end

max = String.to_integer(System.get_env("MAX_ARTIFACTS", "5"))
corpus = Equivalence.corpus(spec, found, max_artifacts: max)
old = Equivalence.outcomes(corpus, Equivalence.contract_issues(Module.concat([legacy]), name))
new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
report = Equivalence.compare(old, new, allow: [{:new_stricter, ~r/^(?!base:)/}])

bases = for {"base:" <> _, a} <- corpus, do: a
base_bad = for {"base:" <> _ = l, o} <- new, not o["accept"], do: {l, o["issues"] |> Enum.take(3)}
old_bad = for {"base:" <> _ = l, o} <- old, not o["accept"], do: l

IO.puts(
  "#{name}: found=#{length(found)} bases=#{length(bases)} corpus=#{length(corpus)} total=#{report.total} agree=#{report.agree} unexpected=#{length(report.unexpected)} new_rejects_base=#{length(base_bad)} old_rejects_base=#{length(old_bad)}"
)

for u <- Enum.take(report.unexpected, 8), do: IO.puts("  UNEXPECTED #{inspect(u, limit: 6, printable_limit: 200)}")
for {l, i} <- Enum.take(base_bad, 3), do: IO.puts("  BASE REJECTED #{l} #{inspect(i, limit: 4, printable_limit: 200)}")

kinds = report.differences |> Enum.frequencies_by(& &1.kind)
IO.puts("  differences: #{inspect(kinds)}")

if rest == ["write"] do
  dir = Path.join(out, "test/fixtures/equivalence")
  File.mkdir_p!(dir)
  Equivalence.write_snapshot!(Path.join(dir, "#{name}.json"), corpus, Equivalence.contract_issues(Module.concat([legacy]), name))
  if not raw?,
    do: File.write!(Path.join(dir, "#{name}.artifacts.json"), JSON.encode!(bases))
  IO.puts("  wrote #{dir}/#{name}.json")
end
