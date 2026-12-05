defmodule OrbitalOracle do
  @moduledoc """
  Behaviour oracle for the package decomposition refactor.

  `generate/2` writes a deterministic corpus of artifacts (schemas, study results, validation
  reports, mission analyses) by driving the library's public mix tasks and functions.
  `diff/3` compares two corpora with canonical JSON and a float tolerance.
  """

  alias OrbitalOracle.{Canonical, Diff, Jobs}

  @doc "Default oracle home (`$ORBITAL_ORACLE_HOME`)."
  def home do
    System.get_env("ORBITAL_ORACLE_HOME") ||
      "/Users/donovanrost/.herdr/worktrees/ex-orbital-dynamics/worktree-some-more-refactoring/.oracle"
  end

  @doc "Absolute path of a package directory (a path dependency of the oracle project)."
  def package_path(name) do
    Map.fetch!(Mix.Project.deps_paths(), String.to_atom(name))
  end

  @doc """
  Generates the corpus into `dir` (wiped first). `mode` is `:full` or `:quick`.
  Returns the run manifest (job id => status).
  """
  def generate(dir, mode \\ :full) do
    dir = Path.expand(dir)
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    original = File.cwd!()
    Mix.shell(Mix.Shell.Quiet)

    results =
      try do
        for {id, package, spec} <- Jobs.all(mode) do
          started = System.monotonic_time(:millisecond)
          status = run_job(spec, package, dir)
          elapsed = System.monotonic_time(:millisecond) - started
          IO.puts("  #{String.pad_trailing(id, 48)} #{status_label(status)} #{elapsed} ms")
          {id, status}
        end
      after
        File.cd!(original)
        Mix.shell(Mix.Shell.IO)
      end

    manifest = Map.new(results, fn {id, status} -> {id, status_json(status)} end)
    File.write!(Path.join(dir, "_jobs.json"), Canonical.encode(manifest))
    manifest
  end

  @doc "Diffs two corpus directories. Returns `{:ok, file_count}` or `{:diff, lines, count}`."
  def diff(a, b, opts \\ []), do: Diff.run(Path.expand(a), Path.expand(b), opts)

  defp status_label(:ok), do: "ok   "
  defp status_label({:error, _}), do: "ERROR"

  defp status_json(:ok), do: "ok"
  defp status_json({:error, message}), do: "error: " <> message

  defp run_job({:task, task, args}, package, dir) do
    in_package(package, fn ->
      Mix.Task.rerun(task, expand_args(args, dir))
    end)
  end

  defp run_job({:lint_files, subdir}, _package, dir) do
    in_package(:dynamics, fn ->
      checked_in =
        Path.wildcard(Path.join(package_path("orbital_dynamics"), "study_results/*.json"))

      generated = Path.wildcard(Path.join(dir, "study_results/*.json"))

      for {kind, files} <- [{"checked_in", checked_in}, {"generated", generated}],
          file <- files do
        report = OrbitalDynamics.Schema.lint_file_report(file)
        out = Path.join([dir, subdir, kind, Path.basename(file)])
        File.mkdir_p!(Path.dirname(out))
        File.write!(out, Canonical.encode(scrub_paths(report, file)))
      end
    end)
  end

  defp in_package(package, fun) do
    File.cd!(package_path(Jobs.package_dir(package)))

    try do
      fun.()
      :ok
    rescue
      error -> {:error, error |> Exception.message() |> String.slice(0, 500)}
    catch
      kind, reason -> {:error, "#{kind}: #{reason |> inspect() |> String.slice(0, 500)}"}
    end
  end

  # The lint report embeds the absolute input path, which differs per worktree.
  defp scrub_paths(term, file) when is_binary(term) do
    String.replace(term, file, "<input>/" <> Path.basename(file))
  end

  defp scrub_paths(term, file) when is_map(term),
    do: Map.new(term, fn {k, v} -> {k, scrub_paths(v, file)} end)

  defp scrub_paths(term, file) when is_list(term), do: Enum.map(term, &scrub_paths(&1, file))
  defp scrub_paths(term, _file), do: term

  defp expand_args(args, dir) do
    Enum.map(args, fn
      {:out, rel} ->
        path = Path.join(dir, rel)
        File.mkdir_p!(Path.dirname(path))
        path

      {:out_dir, rel} ->
        path = Path.join(dir, rel)
        File.mkdir_p!(path)
        path

      arg ->
        arg
    end)
  end
end
