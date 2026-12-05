defmodule Mix.Tasks.OrbitalOracle.Generate do
  @moduledoc """
  Generates the oracle corpus. Usage: `tools/oracle generate [--quick] [DIR]`.
  DIR defaults to `$ORBITAL_ORACLE_HOME/baseline`.
  """
  use Mix.Task

  @shortdoc "Generates the behaviour oracle corpus"

  @impl Mix.Task
  def run(args) do
    {opts, rest, _} = OptionParser.parse(args, strict: [quick: :boolean])
    mode = if opts[:quick], do: :quick, else: :full
    dir = expand(List.first(rest) || Path.join(OrbitalOracle.home(), "baseline"))
    Mix.Task.run("app.start")
    started = System.monotonic_time(:second)
    IO.puts("oracle generate (#{mode}) -> #{dir}")
    manifest = OrbitalOracle.generate(dir, mode)
    failed = for {id, "error: " <> msg} <- manifest, do: "#{id}: #{msg}"
    elapsed = System.monotonic_time(:second) - started
    IO.puts("done in #{elapsed}s; #{map_size(manifest)} jobs, #{length(failed)} errored")
    Enum.each(failed, &IO.puts("  FAILED #{&1}"))
  end

  @doc "Expands a path relative to the directory the wrapper was invoked from."
  def expand(path), do: Path.expand(path, System.get_env("ORBITAL_ORACLE_CWD") || File.cwd!())
end
