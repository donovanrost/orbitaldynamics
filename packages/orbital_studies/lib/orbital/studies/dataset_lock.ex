defmodule Orbital.Studies.DatasetLock do
  @moduledoc "The reference datasets bound during study preparation, keyed by their roles."
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Astro.EarthOrientation.{Coefficients, Series}
  alias Orbital.Astro.Environment.SourceBoundProvider
  alias Orbital.Foundation.LeapSeconds

  @role ~r/\A[a-z0-9][a-z0-9._-]*\z/
  @ref ~r/\A[a-z0-9][a-z0-9._-]*@sha256:[0-9a-f]{64}\z/
  @doc "Compiled reference tables supplied by this node."
  def baseline, do: core(nil)

  defp core(leaps) do
    [
      entry("erfa_iau2006_2000a", Coefficients.dataset(), %{}),
      entry("leap_seconds", LeapSeconds.dataset(leaps), %{})
    ]
  end

  @doc false
  def verify_node(peer, leaps \\ nil) do
    remote = :erpc.call(peer, __MODULE__, :baseline, [], 5_000)
    with :ok <- compare_baseline(peer, remote), do: verify_pin(peer, leaps)
  catch
    :error, {:erpc, :noconnection} -> {:error, {:node_unavailable, peer}}
    kind, reason -> {:error, {:node_dataset_check_failed, peer, {kind, reason}}}
  end

  defp verify_pin(_, nil), do: :ok

  defp verify_pin(peer, h) do
    expected = {h.dataset.sha256, h.entries, h.expiry}

    case :erpc.call(peer, __MODULE__, :resolve_pin, [h.bytes, h.format, h.dataset.sha256], 5000) do
      ^expected -> :ok
      _ -> {:error, {:node_dataset_check_failed, peer, :leap_table_mismatch}}
    end
  end

  @doc false
  def resolve_pin(bytes, format, sha) do
    with {:ok, h} <- LeapSeconds.pin(bytes, format, sha),
         do: {h.dataset.sha256, h.entries, h.expiry}
  end

  def compare_baseline(peer, actual) do
    case verify(baseline(), actual) do
      :ok ->
        :ok

      {:error, {reason, role, expected, observed}}
      when reason in [:dataset_ref_mismatch, :missing_dataset, :extra_dataset] ->
        {:error, {:node_dataset_mismatch, peer, role, expected, observed}}

      {:error, reason} ->
        {:error, {:node_dataset_check_failed, peer, reason}}
    end
  end

  def bind(source, campaign, positions \\ []),
    do: bind(source, campaign, positions, leaps(source))

  def bind(source, campaign, positions, leaps, atmosphere \\ nil) do
    with {:ok, eop} <- orientation_entries(source),
         {:ok, table} <- campaign_entries(campaign) do
      ephemerides =
        for {body, %Orbital.Astro.Environment.Ephemeris{provenance: %{"file_sha256" => _} = p}} <-
              positions do
          dataset =
            Dataset.new!(%{
              "kind" => "spk",
              "source" => "NAIF SPK",
              "sha256" => p["file_sha256"],
              "byte_count" => p["size_bytes"],
              "provenance" => %{}
            })

          entry("eclipse_" <> Atom.to_string(body), dataset, %{
            "axes" => "eci_j2000",
            "observer" => "earth",
            "target" => Atom.to_string(body)
          })
        end

      {:ok,
       Enum.sort_by(
         core(leaps) ++ weather_entries(atmosphere) ++ eop ++ table ++ ephemerides,
         & &1["role"]
       )}
    end
  end

  defp weather_entries({Orbital.Astro.Environment.NRLMSISE00, opts}) do
    case opts[:weather] do
      %{dataset: %Dataset{} = dataset} -> [entry("space_weather", dataset, %{})]
      _ -> []
    end
  end

  defp weather_entries(_), do: []

  def leaps(%{leap_seconds: h}), do: h
  def leaps(_), do: nil

  defp orientation_entries(%Series{
         dataset: %Dataset{} = dataset,
         provenance: p,
         subdaily: components
       }) do
    selection = %{
      "column_set" => Atom.to_string(p.column_set),
      "subdaily" => Enum.join(components, ",")
    }

    selection =
      if p.format == :eop_c04, do: Map.put(selection, "format", "eop_c04"), else: selection

    {:ok, [entry("earth_orientation", dataset, selection)]}
  end

  defp orientation_entries(%Series{}), do: {:error, :missing_earth_orientation_descriptor}

  defp orientation_entries(_), do: {:ok, []}
  defp campaign_entries(nil), do: {:ok, []}

  defp campaign_entries(%{provider_opts: opts}) do
    with {:ok, dataset} <- SourceBoundProvider.dataset_descriptor(Keyword.fetch!(opts, :dataset)),
         do: {:ok, [entry("campaign_environment", dataset, %{})]}
  end

  defp entry(role, dataset, selection),
    do: %{
      "role" => role,
      "ref" => Dataset.ref(dataset),
      "selection" => selection,
      "dataset" => Dataset.to_map(dataset)
    }

  @doc "Hash the portable role, content reference and selection for each binding."
  def digest(lock) do
    lock
    |> Enum.map(&Map.take(&1, ~w(role ref selection)))
    |> Enum.sort_by(& &1["role"])
    |> Encoding.content_digest()
  end

  @doc "Read and validate the lock recorded by a result artifact."
  def from_result(%{"run" => %{"datasets" => lock}}), do: recorded_lock(lock)
  def from_result(%{run: %{"datasets" => lock}}), do: recorded_lock(lock)
  def from_result(_), do: {:error, :no_dataset_lock_recorded}

  defp recorded_lock(lock) do
    with {:ok, _} <- index(lock) do
      if Enum.all?(lock, &Map.has_key?(&1, "dataset")),
        do: {:ok, lock},
        else: {:error, :missing_dataset_descriptor}
    end
  end

  @doc false
  def schema(mode) when mode in [:expected, :recorded] do
    properties = %{
      "role" => %{"type" => "string", "pattern" => Orbital.Artifact.Patterns.dataset_role()},
      "ref" => %{"type" => "string", "pattern" => Orbital.Artifact.Patterns.dataset_ref()},
      "selection" => %{"type" => "object", "additionalProperties" => %{"type" => "string"}},
      "dataset" => Dataset.input_schema()
    }

    required =
      if mode == :recorded, do: ~w(role ref selection dataset), else: ~w(role ref selection)

    %{
      "type" => "array",
      "items" => %{
        "type" => "object",
        "additionalProperties" => false,
        "properties" => properties,
        "required" => required
      }
    }
  end

  def verify_option(opts, actual) do
    case Keyword.fetch(opts, :expected_datasets) do
      {:ok, expected} -> verify(expected, actual)
      :error -> :ok
    end
  end

  def verify(expected, actual) do
    with {:ok, expected} <- index(expected), {:ok, actual} <- index(actual) do
      roles = Enum.sort(Enum.uniq(Map.keys(expected) ++ Map.keys(actual)))

      Enum.reduce_while(roles, :ok, fn role, _ ->
        case compare(role, expected[role], actual[role]) do
          :ok -> {:cont, :ok}
          error -> {:halt, error}
        end
      end)
    end
  end

  defp compare(role, nil, a), do: {:error, {:extra_dataset, role, nil, a["ref"]}}
  defp compare(role, e, nil), do: {:error, {:missing_dataset, role, e["ref"], nil}}

  defp compare(role, e, a) do
    cond do
      e["ref"] != a["ref"] ->
        {:error, {:dataset_ref_mismatch, role, e["ref"], a["ref"]}}

      e["selection"] != a["selection"] ->
        {:error, {:dataset_selection_mismatch, role, e["ref"], e["selection"], a["selection"]}}

      true ->
        :ok
    end
  end

  @doc false
  def index(entries) when is_list(entries) do
    Enum.reduce_while(entries, {:ok, %{}}, fn entry, {:ok, index} ->
      with %{"role" => role, "ref" => ref, "selection" => selection} <- entry,
           true <-
             is_binary(role) and Regex.match?(@role, role) and is_binary(ref) and
               Regex.match?(@ref, ref),
           true <-
             is_map(selection) and
               Enum.all?(selection, fn {k, v} -> is_binary(k) and is_binary(v) end),
           true <- Map.keys(entry) -- ~w(role ref selection dataset) == [],
           :ok <- check_descriptor(Map.fetch(entry, "dataset"), ref) do
        if Map.has_key?(index, role),
          do: {:halt, {:error, {:duplicate_dataset_role, role}}},
          else: {:cont, {:ok, Map.put(index, role, entry)}}
      else
        _ -> {:halt, {:error, :invalid_dataset_lock_entry}}
      end
    end)
  end

  def index(_), do: {:error, :invalid_dataset_lock}
  defp check_descriptor(:error, _), do: :ok

  defp check_descriptor({:ok, value}, ref) do
    with {:ok, dataset} <- Dataset.from_map(value), true <- Dataset.ref(dataset) == ref, do: :ok
  end
end
