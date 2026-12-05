defmodule Mix.Tasks.OrbitalOracle.Diff do
  @moduledoc """
  Diffs two corpora. Usage: `tools/oracle diff A B [--tolerance 1.0e-12] [--max-paths N]`.
  Exit status is non-zero when they differ.
  """
  use Mix.Task

  @shortdoc "Diffs two behaviour oracle corpora"

  @impl Mix.Task
  def run(args) do
    {opts, rest, _} =
      OptionParser.parse(args,
        strict: [tolerance: :float, max_paths: :integer, ignore_missing_b: :boolean]
      )

    [a, b] =
      case rest do
        [a, b] -> [a, b]
        _ -> Mix.raise("usage: tools/oracle diff A B [--tolerance F] [--max-paths N]")
      end

    expand = &Mix.Tasks.OrbitalOracle.Generate.expand/1

    case OrbitalOracle.diff(expand.(a), expand.(b), opts) do
      {:ok, n} ->
        IO.puts("identical (#{n} files)")

      {:diff, lines, count} ->
        Enum.each(lines, &IO.puts/1)
        IO.puts("#{count} files differ")
        System.halt(1)
    end
  end
end
