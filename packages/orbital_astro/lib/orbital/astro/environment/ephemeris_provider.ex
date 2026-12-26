defmodule Orbital.Astro.Environment.EphemerisProvider do
  @moduledoc """
  Environment products for a prepared `Orbital.Astro.Environment.Ephemeris` pair.
  Pass `prepared: handle` and `tdb_seconds: seconds` to `fetch/2`.
  """
  @behaviour Orbital.Astro.Environment.Provider
  alias Orbital.Astro.Environment.{Ephemeris, EphemerisTime}
  @provider_id "environment.provider.ephemeris.spk"
  @impl true
  def id, do: "ephemeris_provider"

  @impl true
  def capabilities do
    %{
      "id" => @provider_id,
      "schema_contract" => "environment_provider_capability.v1",
      "category" => "ephemeris",
      "model" => "spk_geometric_state",
      "source" => "caller_supplied_spk",
      "validation_level" => "analysis",
      "coverage" => %{"time_scale" => "tdb", "coverage_policy" => "requires_preparation"},
      "interpolation" => "chebyshev",
      "supported_bodies" => [],
      "outputs" => [],
      "network_access" => false,
      "known_limits" => [
        "geometric only, without light time or aberration",
        "no relativistic BCRS to GCRS transformation",
        "TDB-compatible coordinates",
        "TT conversion defaults to Circular 179. Select Fairhead–Bretagnon via time_options.",
        "epoch conversion accuracy and leap-second coverage apply",
        "SPK frame 1 is treated as ICRF"
      ]
    }
  end

  def configured_capability(opts) do
    case opts[:prepared] do
      %Ephemeris{} = p ->
        outputs =
          ["position"] ++
            if(p.outputs == :state, do: ["velocity"], else: []) ++
            if p.target == 10 and p.observer != 10, do: ["sun_direction"], else: []

        {:ok,
         Map.merge(base(p), %{
           "coverage" => %{"time_scale" => "tdb", "starts_at_s" => p.lo, "ends_at_s" => p.hi},
           "supported_bodies" => [Ephemeris.body_name(p.observer)],
           "supported_frames" => [Atom.to_string(p.axes)],
           "supported_time_scales" => ["tdb"],
           "outputs" => outputs,
           "provenance" => p.provenance,
           "parameters" => %{
             "target" => p.target,
             "observer" => p.observer,
             "axes" => Atom.to_string(p.axes)
           }
         })}

      _ ->
        {:error, :missing_prepared_ephemeris}
    end
  end

  @impl true
  def fetch(kind, opts) do
    body = Keyword.get(opts, :body)
    frame = Keyword.get(opts, :frame)

    with %Ephemeris{} = p <- Keyword.get(opts, :prepared),
         true <-
           is_nil(body) or
             (is_atom(body) and Atom.to_string(body) == Ephemeris.body_name(p.observer)),
         true <-
           is_nil(frame) or frame == p.axes or
             (p.axes == :icrf and p.observer == 399 and frame == :gcrf),
         {:ok, t, model} <-
           EphemerisTime.query_time(opts, Keyword.get(opts, :time_options, [])) do
      case value(kind, p, t) do
        {:error, _} = error ->
          error

        vector ->
          {:ok,
           %{
             "provider_id" => provider_id(p),
             Atom.to_string(kind) => Tuple.to_list(vector),
             "target" => p.target,
             "observer" => p.observer,
             "frame" => Atom.to_string(p.axes),
             "prepared_sha256" => p.identity,
             "provenance" => provenance(p, model)
           }}
      end
    else
      false -> {:error, :ephemeris_frame_or_origin_mismatch}
      {:error, _} = error -> error
      _ -> {:error, :missing_prepared_ephemeris}
    end
  end

  defp provider_id(%{provenance: %{"kind" => "analytic", "model" => model}}),
    do: "environment.provider.ephemeris." <> model

  defp provider_id(_), do: @provider_id

  defp base(%{provenance: %{"kind" => "analytic"} = source} = p) do
    capabilities()
    |> Map.merge(Map.take(source, ~w(model source)))
    |> Map.merge(%{
      "id" => provider_id(p),
      "known_limits" =>
        Map.get(source, "known_limits", [
          "Geometric analytic fit. DE440 errors are sampled maxima, not guarantees."
        ])
    })
  end

  defp base(_), do: capabilities()

  defp provenance(%{provenance: %{"kind" => "analytic"} = source}, model) do
    if model, do: Map.put(source, "tdb_model", model), else: source
  end

  defp provenance(p, model) do
    source = %{
      "content_sha256" => p.provenance["file_sha256"],
      "dataset_semantic_sha256" => p.identity,
      "coverage" => %{"starts_at_s" => p.lo, "ends_at_s" => p.hi, "time_scale" => "tdb"}
    }

    if model, do: Map.put(source, "tdb_model", model), else: source
  end

  defp value(:position, p, t), do: Ephemeris.position(p, t)

  defp value(:velocity, p, t) do
    with {pos, v} when is_tuple(pos) <- Ephemeris.state(p, t), do: v
  end

  defp value(:sun_direction, %{target: 10} = p, t) do
    with {x, y, z} <- Ephemeris.position(p, t) do
      norm = :math.sqrt(x * x + y * y + z * z)
      if norm > 0, do: {x / norm, y / norm, z / norm}, else: {:error, :undefined_sun_direction}
    end
  end

  defp value(kind, _, _), do: {:error, {:unsupported_environment_product, kind}}
end
