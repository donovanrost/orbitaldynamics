defmodule Mix.Tasks.OrbitalOracle.Check do
  @moduledoc """
  Generates a fresh corpus into `$ORBITAL_ORACLE_HOME/current-<checkout dir name>` and diffs it
  against a reference corpus.

  Usage: `tools/oracle check [--against integration|baseline]`.

  - `integration` (the default when it exists): the corpus of the integration branch tip, refreshed
    by the orchestrator after every merge. A node's diff then shows only that node's changes.
  - `baseline`: the S1 baseline from before the refactor. Milestones diff against this.
  (Always a full run, about 45 s; `generate --quick` exists but saves
  little, so check does not use it.)
  """
  use Mix.Task

  @shortdoc "Generates a corpus and diffs it against the baseline"

  @impl Mix.Task
  def run(args) do
    {opts, _} = OptionParser.parse!(args, strict: [against: :string])

    # One corpus per checkout, so parallel worktrees never overwrite each other's run.
    checkout = File.cwd!() |> Path.join("../..") |> Path.expand() |> Path.basename()
    current = Path.join(OrbitalOracle.home(), "current-" <> checkout)
    Mix.Task.run("orbital_oracle.generate", [current])
    reference = reference(opts[:against])
    IO.puts("reference corpus: #{reference}")

    case OrbitalOracle.diff(reference, current) do
      {:ok, n} ->
        IO.puts("identical to #{Path.basename(reference)} (#{n} files)")

      {:diff, lines, count} ->
        Enum.each(lines, &IO.puts/1)
        IO.puts("#{count} files differ")
        System.halt(1)
    end
  end

  defp reference(nil) do
    integration = Path.join(OrbitalOracle.home(), "integration")
    if File.dir?(integration), do: integration, else: Path.join(OrbitalOracle.home(), "baseline")
  end

  defp reference(name) when name in ["integration", "baseline"],
    do: Path.join(OrbitalOracle.home(), name)

  defp reference(other), do: Mix.raise("unknown --against #{inspect(other)}")
end
