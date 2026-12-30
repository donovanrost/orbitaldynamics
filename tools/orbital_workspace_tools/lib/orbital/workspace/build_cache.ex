defmodule Orbital.Workspace.BuildCache do
  @moduledoc """
  Refreshes first-party consumers when their dependencies change.

  Elixir 1.20 can recheck a caller without updating the return type it inferred
  from another app. Remove this guard once the pinned compiler reinfers those
  signatures on incremental builds.

  Register compile-time inputs outside a dependency's mix.exs, lib, src,
  include, priv and config in `@external_inputs`.
  """

  alias Orbital.Workspace.Packages

  @external_inputs %{
    "orbital_workspace_tools" => ["../../crates/members"],
    "orbital_evidence" => ["../orbital_fixtures/standard_suites/index.json"]
  }

  def prepare(dir, env) when env in [:dev, :test] do
    if System.get_env("MIX_BUILD_ROOT") || System.get_env("MIX_TARGET", "host") != "host" do
      Mix.raise("workspace checks require the default per-project Mix build directory")
    end

    lock = File.read(Path.join(dir, "mix.lock"))
    {_digest, apps} = visit(dir, env, %{})
    lib = directory!(dir, ["_build", Atom.to_string(env), "lib"])

    for {app, {_inputs, deps}} <- apps,
        expected = digest({lock, deps}),
        refresh?(directory!(lib, [app]), expected),
        do: {dir, env, app, expected}
  end

  # Mix may recreate path dependency directories when the app file is absent.
  # A normal failure (including a failed test) still leaves only outputs
  # built against the current inputs. Retry cleanup after signal exits.
  def record(_pending, status) when status >= 128, do: []

  def record(pending, _status) do
    for {dir, env, app, expected} <- pending do
      build = directory!(dir, ["_build", Atom.to_string(env), "lib", app])
      File.write!(Path.join(build, ".orbital-deps"), expected, [:exclusive])
      app
    end
  end

  # Each app contributes its own sources to its parents' digests only.
  # Mix still compiles edits within a single app incrementally.
  defp visit(dir, env, seen) do
    app = Path.basename(dir)

    case seen do
      %{^app => :visiting} ->
        Mix.raise("cyclic path dependency at #{dir}")

      %{^app => {inputs, _}} ->
        {inputs, seen}

      _ ->
        project = File.read!(Path.join(dir, "mix.exs"))

        if env != :prod and project_app(project) != app do
          Mix.raise("expected a literal app: :#{app} in #{dir}/mix.exs")
        end

        {deps, seen} =
          project
          |> Packages.parse_path_deps()
          |> Enum.filter(fn {_, _, only} ->
            is_nil(only) or ":#{env}" in String.split(only, ~r/[\s,\[\]]+/)
          end)
          |> Enum.map_reduce(Map.put(seen, app, :visiting), fn {name, path, _}, acc ->
            child = Path.expand(path, dir)

            if Path.basename(child) != Atom.to_string(name),
              do: Mix.raise("unexpected dependency path #{child}")

            visit(child, :prod, acc)
          end)

        inputs = if env == :prod, do: digest({app, project, sources(dir), deps})
        {inputs, Map.put(seen, app, {inputs, deps})}
    end
  end

  defp project_app(project) do
    project
    |> Code.string_to_quoted!()
    |> Macro.prewalker()
    |> Enum.find_value(fn
      {:app, name} when is_atom(name) -> Atom.to_string(name)
      _ -> nil
    end)
  end

  defp sources(dir) do
    paths = Path.wildcard(Path.join(dir, "{lib,src,include,priv,config}/**/*"), match_dot: true)

    files =
      for path <- paths,
          not Regex.match?(~r"/priv/[^/]+\.so(?:\.[a-zA-Z0-9]{6})?$", path),
          File.regular?(path),
          do: {Path.relative_to(path, dir), File.read!(path)}

    external =
      for path <- Map.get(@external_inputs, Path.basename(dir), []),
          do: {path, File.read!(Path.expand(path, dir))}

    external ++ files
  end

  defp digest(term), do: :erlang.md5(:erlang.term_to_binary(term))

  # Never traverse a link in the build path. The app's priv link points
  # back into the checkout and must survive along with native build products.
  defp directory!(base, parts) do
    Enum.reduce(parts, base, fn part, parent ->
      path = Path.join(parent, part)

      case File.mkdir(path) do
        :ok ->
          :ok

        {:error, :eexist} ->
          if File.lstat!(path).type != :directory, do: Mix.raise("unsafe build directory #{path}")

        {:error, reason} ->
          raise File.Error, reason: reason, action: "create directory", path: path
      end

      path
    end)
  end

  defp refresh?(dir, expected) do
    stamp = Path.join(dir, ".orbital-deps")

    case File.lstat(stamp) do
      {:ok, %{type: :regular}} -> :ok
      {:error, :enoent} -> :ok
      _ -> Mix.raise("unsafe build stamp #{stamp}")
    end

    if File.read(stamp) != {:ok, expected} do
      if File.exists?(stamp), do: File.rm!(stamp)
      for subdir <- ~w(ebin consolidated), do: File.rm_rf!(Path.join(dir, subdir))

      # Keep ExUnit's failed-test selection and other non-compiler state.
      mix = directory!(dir, [".mix"])

      for file <- File.ls!(mix), String.starts_with?(file, "compile.") do
        File.rm_rf!(Path.join(mix, file))
      end

      true
    else
      false
    end
  end
end
