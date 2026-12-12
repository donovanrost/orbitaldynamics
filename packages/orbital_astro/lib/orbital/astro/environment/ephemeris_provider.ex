defmodule Orbital.Astro.Environment.EphemerisProvider do
  @moduledoc """
  Environment products for a prepared `Orbital.Astro.Environment.Ephemeris` pair.
  Pass `prepared: handle` and `tdb_seconds: seconds` to `fetch/2`.
  """
  @behaviour Orbital.Astro.Environment.Provider
  alias Orbital.Astro.Environment.Ephemeris
  @impl true
  def id, do: "ephemeris_provider"

  @impl true
  def capabilities do
    %{
      "id" => "environment.provider.ephemeris.spk",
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
         Map.merge(capabilities(), %{
           "coverage" => %{"time_scale" => "tdb", "starts_at_s" => p.lo, "ends_at_s" => p.hi},
           "supported_bodies" => [Ephemeris.body_name(p.target)],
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
    with %Ephemeris{} = p <- opts[:prepared] do
      case value(kind, p, opts[:tdb_seconds]) do
        {:error, _} = error ->
          error

        vector ->
          {:ok,
           %{
             Atom.to_string(kind) => Tuple.to_list(vector),
             "target" => p.target,
             "observer" => p.observer,
             "frame" => Atom.to_string(p.axes),
             "prepared_sha256" => p.identity
           }}
      end
    else
      _ -> {:error, :missing_prepared_ephemeris}
    end
  end

  defp value(_, _, t) when not is_number(t), do: {:error, {:invalid_option, :tdb_seconds}}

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
