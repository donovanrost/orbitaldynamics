defmodule Orbital.Workspace.Gate do
  @moduledoc """
  Plans and runs the per-package gate (`tools/gate`, `mix orbital.gate`).

  For each selected package, in dependency order, the gate runs

    1. `mix compile --force --warnings-as-errors`
    2. `mix format --check-formatted`
    3. `mix test --exclude test --warnings-as-errors` (compiles the tests, runs none)
    4. `mix orbital.layers`

  and finally `mix orbital.packages` once for the workspace. The selection is the requested
  packages plus every package that depends on them (unless `dependents: false`). Applications
  under `apps/` are never selected.
  """

  alias Orbital.Workspace.Packages

  @type step :: %{label: String.t(), dir: Path.t(), cmd: String.t(), args: [String.t()]}

  @steps [
    {"compile", ["compile", "--force", "--warnings-as-errors"]},
    {"format", ["format", "--check-formatted"]},
    {"tests compile", ["test", "--exclude", "test", "--warnings-as-errors"]},
    {"layers", ["orbital.layers"]}
  ]

  @doc """
  Returns the selected package names in dependency order (dependencies first).

  Names may be given with or without the `orbital_` prefix. Raises on unknown packages.
  """
  @spec select(map(), [String.t() | atom()], keyword()) :: [atom()]
  def select(discovered, requested, opts \\ []) do
    libraries = for {name, %{kind: :package}} <- discovered, do: name

    requested = Enum.map(requested, &resolve_name!(&1, libraries))

    selected =
      if Keyword.get(opts, :dependents, true),
        do: with_dependents(discovered, requested),
        else: Enum.uniq(requested)

    order(discovered, selected)
  end

  defp resolve_name!(name, libraries) do
    name = to_string(name)

    Enum.find(libraries, &(Atom.to_string(&1) == name)) ||
      Enum.find(libraries, &(Atom.to_string(&1) == "orbital_" <> name)) ||
      raise Mix.Error,
        message:
          "unknown package #{inspect(name)} (known: #{libraries |> Enum.sort() |> Enum.join(", ")}). " <>
            "Applications under apps/ are not part of the gate."
  end

  defp with_dependents(discovered, requested), do: grow(discovered, MapSet.new(requested))

  defp grow(discovered, set) do
    next =
      for {name, %{kind: :package, edges: edges}} <- discovered,
          not MapSet.member?(set, name),
          Enum.any?(edges, &MapSet.member?(set, &1.to)),
          into: set,
          do: name

    if MapSet.equal?(next, set), do: Enum.sort(set), else: grow(discovered, next)
  end

  # Kahn's algorithm, alphabetical among ready packages.
  defp order(discovered, selected) do
    selected = MapSet.new(selected)

    deps =
      Map.new(selected, fn name ->
        {name, for(e <- discovered[name].edges, MapSet.member?(selected, e.to), do: e.to)}
      end)

    do_order(deps, [])
  end

  defp do_order(deps, acc) when map_size(deps) == 0, do: Enum.reverse(acc)

  defp do_order(deps, acc) do
    ready = for {name, []} <- deps, do: name

    case Enum.sort(ready) do
      [] ->
        raise Mix.Error,
          message:
            "dependency cycle among #{deps |> Map.keys() |> Enum.sort() |> Enum.join(", ")}"

      [next | _rest] ->
        do_order(deps |> Map.delete(next) |> Map.new(fn {k, v} -> {k, v -- [next]} end), [
          next | acc
        ])
    end
  end

  @doc "Expands the selected packages into the ordered list of steps to run."
  @spec plan(Path.t(), map(), [atom()], keyword()) :: [step()]
  def plan(root, discovered, selected, opts \\ []) do
    package_steps =
      for name <- selected, {label, args} <- @steps do
        %{label: "#{name}: #{label}", dir: discovered[name].dir, cmd: "mix", args: args}
      end

    workspace_step =
      if Keyword.get(opts, :packages_check, true) and selected != [] do
        [
          %{
            label: "workspace: packages",
            dir: Path.join(root, "tools/orbital_workspace_tools"),
            cmd: "mix",
            args: ["orbital.packages", "--root", root]
          }
        ]
      else
        []
      end

    cargo_steps =
      if opts[:cargo] do
        consumers =
          root
          |> Path.join("examples/*_consumer/src/main.rs")
          |> Path.wildcard()
          |> Enum.map(&Path.relative_to(&1, root))
          |> Enum.sort()

        for {label, cmd, args} <- [
              {"format", "cargo", ~w(fmt --check)},
              {"consumer format", "rustfmt", ~w(--edition 2024 --check) ++ consumers},
              {"clippy", "cargo", ~w(clippy --all-targets --locked --offline -- -D warnings)},
              {"doc", "cargo", ~w(doc --no-deps --locked --offline)}
            ],
            cmd != "rustfmt" or consumers != [] do
          env = if label == "doc", do: [{"RUSTDOCFLAGS", "-D warnings"}], else: []
          %{label: "cargo: #{label}", dir: root, cmd: cmd, args: args, env: env}
        end
      else
        []
      end

    cargo_steps ++ package_steps ++ workspace_step
  end

  @doc """
  Runs `steps` with `runner` (a function from step to `{exit_status, output_already_printed}`)
  and stops at the first failure. Returns `{:ok, results}` or `{:error, results}`, with a
  result `%{step, status, seconds}` for each step that ran.
  """
  @spec run([step()], (step() -> non_neg_integer())) :: {:ok | :error, [map()]}
  def run(steps, runner \\ &run_step/1) do
    Enum.reduce_while(steps, {:ok, []}, fn step, {:ok, results} ->
      {micros, status} = :timer.tc(fn -> runner.(step) end)
      result = %{step: step, status: status, seconds: micros / 1_000_000}

      if status == 0,
        do: {:cont, {:ok, [result | results]}},
        else: {:halt, {:error, [result | results]}}
    end)
    |> then(fn {tag, results} -> {tag, Enum.reverse(results)} end)
  end

  @doc "Runs one step as an OS process in its directory, streaming its output."
  @spec run_step(step()) :: non_neg_integer()
  def run_step(%{label: label, dir: dir, cmd: cmd, args: args} = step) do
    IO.puts("\n==> #{label}  (#{cmd} #{Enum.join(args, " ")} in #{dir})")

    case System.find_executable(cmd) do
      nil ->
        IO.puts("#{cmd} not found on PATH")
        127

      executable ->
        {_out, status} =
          System.cmd(executable, args,
            cd: dir,
            into: IO.stream(:stdio, :line),
            stderr_to_stdout: true,
            env:
              Map.get(step, :env, []) ++
                [
                  {"MIX_ENV", nil},
                  {"MIX_EXS", nil},
                  {"MIX_BUILD_PATH", nil},
                  {"MIX_DEPS_PATH", nil}
                ]
          )

        status
    end
  end

  @doc "Formats the PASS/FAIL summary for `results` of a run of `planned` steps."
  @spec summary(:ok | :error, [map()], [step()]) :: String.t()
  def summary(outcome, results, planned) do
    lines =
      for %{step: step, status: status, seconds: seconds} <- results do
        mark = if status == 0, do: "PASS", else: "FAIL"
        "  #{mark}  #{step.label}  (#{Float.round(seconds, 1)}s)"
      end

    skipped = length(planned) - length(results)
    total = results |> Enum.reduce(0.0, &(&1.seconds + &2)) |> Float.round(1)

    footer =
      case outcome do
        :ok ->
          "GATE PASS: #{length(results)} steps in #{total}s"

        :error ->
          failed = List.last(results)

          "GATE FAIL: #{failed.step.label} exited #{failed.status}; #{skipped} step(s) not run (#{total}s)"
      end

    Enum.join(["", "Gate summary" | lines] ++ [footer], "\n")
  end

  @doc "Re-exports the dependency discovery used by the gate."
  defdelegate discover(root), to: Packages
end
