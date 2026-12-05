defmodule Mix.Tasks.OrbitalOracle.Check do
  @moduledoc """
  Generates a fresh corpus into `$ORBITAL_ORACLE_HOME/current-<checkout dir name>` and diffs it against the baseline.
  Usage: `tools/oracle check`. (Always a full run, about 45 s; `generate --quick` exists but saves
  little, so check does not use it.)
  """
  use Mix.Task

  @shortdoc "Generates a corpus and diffs it against the baseline"

  @impl Mix.Task
  def run(_args) do
    # One corpus per checkout, so parallel worktrees never overwrite each other's run.
    checkout = File.cwd!() |> Path.join("../..") |> Path.expand() |> Path.basename()
    current = Path.join(OrbitalOracle.home(), "current-" <> checkout)
    Mix.Task.run("orbital_oracle.generate", [current])
    baseline = Path.join(OrbitalOracle.home(), "baseline")

    case OrbitalOracle.diff(baseline, current) do
      {:ok, n} ->
        IO.puts("identical to baseline (#{n} files)")

      {:diff, lines, count} ->
        Enum.each(lines, &IO.puts/1)
        IO.puts("#{count} files differ")
        System.halt(1)
    end
  end
end
