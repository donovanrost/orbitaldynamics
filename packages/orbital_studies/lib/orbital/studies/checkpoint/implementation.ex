defmodule Orbital.Studies.Checkpoint.Implementation do
  @moduledoc false
  alias Orbital.Artifact.{CanonicalTerm, Encoding}

  # An installation is immutable for the lifetime of a worker. Cache the
  # application closure, never study inputs or the set of lazily loaded NIFs.
  def fingerprint(propagator) do
    {owner, {base, _modules}} = installation(propagator)

    fields =
      if owner do
        base
      else
        put_in(base, ["code", "propagator"], digest({propagator, checksum(propagator)}))
      end

    {:ok, Map.put(fields, "sha256", digest(fields))}
  rescue
    error -> {:error, {:implementation_unavailable, Exception.message(error)}}
  end

  # Safe ETF decoding requires result atoms to exist in the reader. Load
  # trusted producers only, never names supplied by the checkpoint. An
  # unavailable optional module cannot relax the decoder's safe mode.
  def preload(propagator) do
    {_, {_, modules}} = installation(propagator)
    _ = Code.ensure_all_loaded([propagator | modules])
    :ok
  end

  defp installation(propagator) do
    owner = Application.get_application(propagator) || load_owner(propagator)
    apps = [:orbital_astro, owner] |> Enum.reject(&is_nil/1) |> Enum.uniq() |> Enum.sort()
    key = {__MODULE__, apps}

    base =
      case :persistent_term.get(key, nil) do
        nil ->
          value = build(apps)
          :persistent_term.put(key, value)
          value

        value ->
          value
      end

    {owner, base}
  end

  # A code-only peer may have the application on its path without starting it.
  defp load_owner(module) do
    with path when is_list(path) <- :code.which(module),
         [spec] <- Path.wildcard(Path.join(Path.dirname(path), "*.app")),
         {:ok, [{:application, app, _}]} <- :file.consult(spec) do
      Application.load(app)
      Application.get_application(module)
    else
      _ -> nil
    end
  end

  defp build(roots) do
    apps = Enum.reduce(roots, MapSet.new(), &visit/2) |> Enum.sort()
    versions = Map.new(apps, &{Atom.to_string(&1), to_string(Application.spec(&1, :vsn))})

    code =
      Map.new(apps, fn app ->
        rows = Application.spec(app, :modules) |> Enum.sort() |> Enum.map(&{&1, checksum(&1)})
        {Atom.to_string(app), digest(rows)}
      end)

    native =
      for app <- apps,
          file <- Path.wildcard(Path.join(:code.priv_dir(app), "*.{so,dylib,dll}")),
          into: %{} do
        {Atom.to_string(app) <> "/" <> Path.basename(file), Encoding.sha256_hex(File.read!(file))}
      end

    fields = %{
      "code" => code,
      "native" => native,
      "runtime" => %{
        "applications" => versions,
        "elixir_version" => System.version(),
        "otp_release" => to_string(:erlang.system_info(:otp_release)),
        "erts_version" => to_string(:erlang.system_info(:version)),
        "system_architecture" => to_string(:erlang.system_info(:system_architecture)),
        "nif_version" => to_string(:erlang.system_info(:nif_version))
      }
    }

    {fields, Enum.flat_map(apps, &Application.spec(&1, :modules))}
  end

  defp visit(app, seen) do
    if MapSet.member?(seen, app) do
      seen
    else
      case Application.load(app) do
        :ok -> :ok
        {:error, {:already_loaded, ^app}} -> :ok
        {:error, reason} -> raise ArgumentError, "cannot load #{app}: #{inspect(reason)}"
      end

      Application.spec(app, :applications)
      |> Enum.filter(&String.starts_with?(Atom.to_string(&1), "orbital_"))
      |> Enum.reduce(MapSet.put(seen, app), &visit/2)
    end
  end

  defp checksum(module) do
    if :code.is_loaded(module) == false do
      case :beam_lib.md5(:code.which(module)) do
        {:ok, {^module, md5}} -> md5
        _ -> raise ArgumentError, "cannot identify #{inspect(module)}"
      end
    else
      module.module_info(:md5)
    end
  end

  defp digest(value) do
    {:ok, sha} = CanonicalTerm.digest(value)
    sha
  end

  def difference(expected, actual, path \\ "implementation")
  def difference(same, same, _), do: nil

  def difference(expected, actual, path) when is_map(expected) and is_map(actual) do
    (Map.keys(expected) ++ Map.keys(actual))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.find_value(fn key -> difference(expected[key], actual[key], path <> "." <> key) end)
  end

  def difference(expected, actual, path), do: {path, expected, actual}

  def verify_node(peer, propagator, expected) do
    with {:ok, remote} <- :erpc.call(peer, __MODULE__, :fingerprint, [propagator], 5000) do
      case difference(expected, remote) do
        nil -> :ok
        diff -> {:error, {:node_implementation_mismatch, peer, diff}}
      end
    else
      {:error, reason} -> {:error, {:node_implementation_check_failed, peer, reason}}
    end
  catch
    kind, reason -> {:error, {:node_implementation_check_failed, peer, {kind, reason}}}
  end
end
