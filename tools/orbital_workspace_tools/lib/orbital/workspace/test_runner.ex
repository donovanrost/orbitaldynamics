defmodule Orbital.Workspace.TestRunner do
  @moduledoc """
  Runs Mix and Cargo tests with bounded concurrency (`mix orbital.test`).

  Each project's output goes to its own log file. The caller sees one line per finished
  project, then a summary table; a failing project's log tail is printed when it finishes.
  """

  @tail_lines 60

  @type result :: %{
          name: atom(),
          status: non_neg_integer(),
          seconds: float(),
          log: Path.t() | nil
        }

  @doc """
  Runs `entries` (maps with `:name` and `:dir`) and returns the results in finishing order.

  Options:

    * `:jobs` concurrent projects (default 2)
    * `:args` extra arguments for `mix test` (default `[]`)
    * `:log_dir` where the logs go (default: a fresh directory in the system temp dir)
    * `:runner` `(entry, args, log_path -> exit_status)`, replaceable for tests
    * `:emit` function that receives each output line (default: `Mix.shell().info/1`)
  """
  @spec run([map()], keyword()) :: [result()]
  def run(entries, opts \\ []) do
    jobs = max(Keyword.get(opts, :jobs, 2), 1)
    args = Keyword.get(opts, :args, [])
    runner = Keyword.get(opts, :runner, &run_test/3)
    emit = Keyword.get(opts, :emit, &default_emit/1)
    log_dir = Keyword.get_lazy(opts, :log_dir, &default_log_dir/0)
    File.mkdir_p!(log_dir)
    total = length(entries)

    emit.("Logs: #{log_dir}")

    entries
    |> Task.async_stream(
      fn entry ->
        log = Path.join(log_dir, "#{entry.name}.log")
        emit.("  start  #{entry.name}")
        {micros, status} = :timer.tc(fn -> runner.(entry, args, log) end)
        %{name: entry.name, status: status, seconds: micros / 1_000_000, log: log}
      end,
      max_concurrency: jobs,
      ordered: false,
      timeout: :infinity
    )
    |> Enum.with_index(1)
    |> Enum.map(fn {{:ok, result}, index} ->
      emit.(finished_line(result, index, total))
      if result.status != 0, do: emit.(failure_tail(result))
      result
    end)
  end

  defp default_emit(line), do: Mix.shell().info(line)

  defp default_log_dir do
    Path.join(System.tmp_dir!(), "orbital_test_#{System.pid()}")
  end

  @doc "Selects the test command, forwarding extra arguments only to Mix."
  def command(%{kind: :cargo}, _args), do: {"cargo", ~w(test --locked --offline)}
  def command(_, args), do: {"mix", ["test" | args]}

  @doc "Runs a selected unit in its own directory and writes combined output to the log."
  def run_test(%{dir: dir} = entry, args, log) do
    {cmd, argv} = command(entry, args)

    case System.find_executable(cmd) do
      nil ->
        File.write!(log, "#{cmd} not found on PATH\n")
        127

      executable ->
        {_out, status} =
          System.cmd(executable, argv,
            cd: dir,
            into: File.stream!(log),
            stderr_to_stdout: true,
            env: [
              {"MIX_ENV", nil},
              {"MIX_EXS", nil},
              {"MIX_BUILD_PATH", nil},
              {"MIX_DEPS_PATH", nil}
            ]
          )

        status
    end
  end

  @doc "The live line printed when a project finishes."
  @spec finished_line(result(), pos_integer(), pos_integer()) :: String.t()
  def finished_line(result, index, total) do
    counter = String.pad_leading("#{index}", String.length("#{total}"))
    "[#{counter}/#{total}] #{mark(result)}  #{result.name}  #{format_seconds(result.seconds)}"
  end

  @doc "The last lines of a failed project's log."
  @spec failure_tail(result()) :: String.t()
  def failure_tail(%{name: name, log: log}) do
    tail =
      case File.read(log) do
        {:ok, text} -> text |> String.split("\n") |> Enum.take(-@tail_lines) |> Enum.join("\n")
        {:error, reason} -> "(log unreadable: #{inspect(reason)})"
      end

    "----- #{name}: last #{@tail_lines} log lines (#{log}) -----\n#{String.trim_trailing(tail)}\n-----"
  end

  @doc "The summary table, in the order of `entries`, and the verdict line."
  @spec summary([map()], [result()]) :: String.t()
  def summary(entries, results) do
    by_name = Map.new(results, &{&1.name, &1})
    width = entries |> Enum.map(&String.length(Atom.to_string(&1.name))) |> Enum.max(fn -> 4 end)

    rows =
      for %{name: name} <- entries do
        case by_name[name] do
          nil ->
            "  #{String.pad_trailing(Atom.to_string(name), width)}  NOT RUN"

          result ->
            "  #{String.pad_trailing(Atom.to_string(name), width)}  #{String.pad_trailing(mark(result), 4)}  #{format_seconds(result.seconds)}"
        end
      end

    failed = for %{status: status} = r <- results, status != 0, do: r
    wall = results |> Enum.map(& &1.seconds) |> Enum.sum()

    verdict =
      case failed do
        [] -> "TESTS PASS: #{length(results)} project(s), #{format_seconds(wall)} of test time"
        _ -> "TESTS FAIL: #{Enum.map_join(Enum.reverse(failed), ", ", & &1.name)}"
      end

    Enum.join(["", "Test summary" | rows] ++ ["", verdict], "\n")
  end

  defp mark(%{status: 0}), do: "PASS"
  defp mark(_result), do: "FAIL"

  defp format_seconds(seconds) when seconds >= 60 do
    "#{div(round(seconds), 60)}m#{String.pad_leading("#{rem(round(seconds), 60)}", 2, "0")}s"
  end

  defp format_seconds(seconds), do: "#{Float.round(seconds * 1.0, 1)}s"
end
