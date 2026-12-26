defmodule Orbital.Conjunction.Screening.Policy do
  @moduledoc "Explicit policy for triaging a collection of received CDMs. See the package README for the wire fields."
  alias Orbital.Artifact.Encoding
  defstruct [:fields, :digest]

  @sources ~w(caller_combined cara_relative_hbr ccsds_hbr_pair operator_hbr_pair exclusion_radius_pair)
  @keys ~w(radius_sensitivity orbit_quality diagnostics variation_boundary dilution_tolerance pc_metric pc_thresholds miss_le_radius_escalates tca_tolerance_s pc_disagreement_log10_tolerance profiles radius_sources caller_combined_m residuals_min_pct rms_max)

  def parse(
        %{
          "pc_thresholds" => %{"high" => high, "elevated" => elevated} = thresholds,
          "radius_sources" => sources,
          "profiles" => profiles
        } = p
      ) do
    with true <- Map.keys(p) -- @keys == [] and map_size(thresholds) == 2,
         true <-
           is_number(high) and is_number(elevated) and 0 <= elevated and elevated < high and
             high <= 1,
         true <-
           not Map.has_key?(p, "radius_sensitivity") or
             match?(
               %{"pc3d" => mode} = m when map_size(m) == 1 and mode in ["off", "when_evaluated"],
               p["radius_sensitivity"]
             ),
         true <-
           not Map.has_key?(p, "orbit_quality") or
             Orbital.Conjunction.Screening.OrbitQuality.valid_policy?(p["orbit_quality"]),
         true <- valid_diagnostics?(Map.get(p, "diagnostics", %{})),
         true <- p["pc_metric"] in ~w(recomputed reported max_of_both),
         true <-
           nonnegative?(p["tca_tolerance_s"]) and
             nonnegative?(p["pc_disagreement_log10_tolerance"]),
         true <- nonnegative?(Map.get(p, "variation_boundary", 0.8)),
         true <-
           nonnegative?(Map.get(p, "dilution_tolerance", 0.001)) and
             Map.get(p, "dilution_tolerance", 0.001) <= 1,
         true <- is_boolean(Map.get(p, "miss_le_radius_escalates", false)),
         true <- is_list(sources) and Enum.uniq(sources) == sources and sources -- @sources == [],
         true <-
           is_map(profiles) and
             Enum.all?(profiles, fn {k, v} ->
               is_binary(k) and String.valid?(k) and v in ~w(sds_annex_c cara)
             end),
         true <- valid_radius?(p, sources),
         true <-
           not Map.has_key?(p, "residuals_min_pct") or
             (nonnegative?(p["residuals_min_pct"]) and p["residuals_min_pct"] <= 100),
         rms = Map.get(p, "rms_max", %{}),
         true <-
           is_map(rms) and
             Enum.all?(rms, fn {k, v} -> is_binary(k) and String.valid?(k) and nonnegative?(v) end) do
      {:ok, %__MODULE__{fields: p, digest: Encoding.content_digest(p)}}
    else
      _ -> {:error, :invalid_screening_policy}
    end
  end

  def parse(_), do: {:error, :invalid_screening_policy}

  defp valid_diagnostics?(m) when is_map(m) do
    floor = Map.get(m, "variation_pc_floor", 0)

    Map.keys(m) -- ~w(max_probability variation_pc_floor pc3d) == [] and
      Map.get(m, "pc3d", "triggered") in ~w(triggered always) and
      Map.get(m, "max_probability", "always") in ~w(always decision_relevant) and
      is_number(floor) and floor >= 0 and floor <= 1
  end

  defp valid_diagnostics?(_), do: false

  defp valid_radius?(p, sources) do
    if "caller_combined" in sources,
      do: nonnegative?(p["caller_combined_m"]),
      else: not Map.has_key?(p, "caller_combined_m")
  end

  defp nonnegative?(x), do: is_number(x) and x >= 0

  def nc_tier(p, nc) do
    cond do
      nc >= p["pc_thresholds"]["high"] -> "high"
      nc >= p["pc_thresholds"]["elevated"] -> "elevated"
      true -> "low"
    end
  end

  def selection(p, reported, computed, miss, radius) do
    values =
      case p["pc_metric"] do
        "reported" -> [reported]
        "recomputed" -> [computed]
        "max_of_both" -> [reported, computed]
      end

    known = Enum.filter(values, &is_number/1)
    lower_bound = Enum.max(known, fn -> nil end)
    complete = length(known) == length(values)
    escalate = p["miss_le_radius_escalates"] == true

    tier =
      cond do
        escalate and is_number(radius) and miss <= radius -> "high"
        is_number(lower_bound) and lower_bound >= p["pc_thresholds"]["high"] -> "high"
        not complete or (escalate and is_nil(radius)) -> "indeterminate"
        lower_bound >= p["pc_thresholds"]["elevated"] -> "elevated"
        true -> "low"
      end

    floor =
      if tier == "indeterminate" and is_number(lower_bound) do
        if lower_bound >= p["pc_thresholds"]["elevated"], do: "elevated", else: "low"
      end

    %{
      "selected_pc" => if(complete, do: lower_bound),
      "tier" => tier,
      "tier_floor" => floor,
      "selected_pc_lower_bound" => if(not complete, do: lower_bound)
    }
  end
end
