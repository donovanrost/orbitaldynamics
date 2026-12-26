defmodule Orbital.Conjunction.Screening.OrbitQuality do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.Foundation.OrbitElements

  @mu 398_600.4418
  @names ~w(geopotential_order ballistic_coefficient srp_coefficient od_span_bounds)
  @missing %{"warn" => "not_evaluated", "fail" => "failed", "not_applicable" => "not_applicable"}
  @fields ~w(CD_AREA_OVER_MASS CR_AREA_OVER_MASS SEDR ACTUAL_OD_SPAN)

  def valid_policy?(%{"edition" => "cara_rev2", "checks" => checks} = config)
      when map_size(config) == 2 and is_map(checks) and map_size(checks) > 0 do
    Enum.all?(checks, fn {name, action} -> name in @names and Map.has_key?(@missing, action) end)
  end

  def valid_policy?(_), do: false

  def attach(row, obj, state, profile, config, entries, index) do
    checks = config["checks"]

    inputs =
      Map.take(obj.additional, ~w(CD_AREA_OVER_MASS CR_AREA_OVER_MASS SEDR))
      |> Map.merge(Map.take(obj.metadata, ~w(EPHEMERIS_NAME GRAVITY_MODEL)))
      |> Map.put("ACTUAL_OD_SPAN", obj.od["ACTUAL_OD_SPAN"])
      |> Map.put("source_deviations", citations(Encoding.encode_value(entries), index))

    inputs =
      if checks["geopotential_order"] || checks["od_span_bounds"],
        do: Map.merge(inputs, elements(state)),
        else: inputs

    outcomes = evaluate(inputs, profile, row["object_type"], checks)

    row
    |> Map.put("orbit_quality_inputs", inputs)
    |> Map.update!("checks", &Map.merge(&1, outcomes))
  end

  defp citations(entries, index) do
    for d <- entries,
        d["object"] == index,
        d["keyword"] in @fields,
        do: Map.take(d, ~w(keyword line supplied interpretation))
  end

  def valid?(u, p, entries) do
    config = p["orbit_quality"]
    profile = p["profiles"][u["originator"]]

    Enum.all?(Enum.with_index(u["objects"], 1), fn {obj, index} ->
      actual = Map.take(obj["checks"], @names)

      if config do
        inputs = Encoding.stringify_keys(obj["orbit_quality_inputs"])

        inputs["source_deviations"] == citations(entries, index) and
          inputs["ACTUAL_OD_SPAN"] ==
            Encoding.stringify_keys(obj["checks"]["propagation_within_fit"]["inputs"]["fit_days"]) and
          actual == evaluate(inputs, profile, obj["object_type"], config["checks"])
      else
        actual == %{} and not Map.has_key?(obj, "orbit_quality_inputs")
      end
    end)
  rescue
    _ -> false
  end

  def elements({:ok, state}) do
    case OrbitElements.from_state(state, @mu) do
      {:ok, %{eccentricity: e, semi_major_axis_km: a, perigee_radius_km: r}}
      when e < 1 and is_number(a) and a > 0 ->
        %{
          "eccentricity" => e,
          "perigee_km" => r - 6378.137,
          "period_min" => 2 * :math.pi() * :math.sqrt(a * a * a / @mu) / 60
        }

      {:ok, _} ->
        %{"state_error" => "non_elliptic"}

      _ ->
        %{"state_error" => "invalid_state"}
    end
  rescue
    ArithmeticError -> %{"state_error" => "numerical_range"}
  end

  def elements({:error, _}), do: %{"state_error" => "state_unavailable"}

  def evaluate(inputs, profile, type, checks) do
    Map.new(checks, fn {name, action} ->
      result =
        cond do
          profile not in ~w(cara sds_annex_c) ->
            %{"status" => "not_applicable", "reason" => "producer"}

          inputs["EPHEMERIS_NAME"] != "NONE" ->
            %{"status" => "not_applicable", "reason" => "operator_ephemeris"}

          true ->
            case evaluate_check(name, inputs, type) do
              {:missing, reason} ->
                %{"status" => @missing[action], "reason" => reason}

              {pass, limits} ->
                Map.merge(limits, %{
                  "status" => if(pass, do: "passed", else: "failed"),
                  "reason" => if(pass, do: "within_bounds", else: "outside_bounds")
                })
            end
        end

      {name, result}
    end)
  end

  defp evaluate_check("geopotential_order", i, _) do
    p = i["perigee_km"]
    e = i["eccentricity"]

    cond do
      not is_number(p) or not is_number(e) ->
        {:missing, i["state_error"] || "missing_state"}

      p < 0 ->
        {:missing, "outside_table"}

      true ->
        minimum = minimum_order(p, e)

        case Regex.run(~r/(?:^|[:\s])(\d{1,6})D\s*(\d{1,6})O\s*\z/i, i["GRAVITY_MODEL"] || "") do
          [_, d, o] ->
            {min(String.to_integer(d), String.to_integer(o)) >= minimum, %{"minimum" => minimum}}

          _ ->
            {:missing, "gravity_model"}
        end
    end
  end

  defp evaluate_check(_, %{"SEDR" => v}, _) when not is_number(v), do: {:missing, "sedr"}

  defp evaluate_check(name, %{"SEDR" => v} = i, type) do
    edr = abs(v)

    if name == "od_span_bounds" do
      case bounds(edr, i["eccentricity"], i["period_min"]) do
        nil -> {:missing, i["state_error"] || "missing_state"}
        {lo, hi} -> range(i["ACTUAL_OD_SPAN"], lo, hi, "actual_od_span")
      end
    else
      drag = name == "ballistic_coefficient"
      key = if drag, do: "CD_AREA_OVER_MASS", else: "CR_AREA_OVER_MASS"

      limit =
        case type do
          "PAYLOAD" -> 0.1
          "ROCKET BODY" -> 0.2
          t when t in ["DEBRIS", "UNKNOWN"] -> if drag, do: 10, else: 1
          _ -> nil
        end

      cond do
        is_nil(limit) -> {:missing, "object_type"}
        not is_number(i[key]) -> {:missing, String.downcase(key)}
        drag and edr <= 1.0e-7 -> range(abs(i[key]), 0, 0, nil)
        true -> range(abs(i[key]), 0.001, limit, nil)
      end
    end
  end

  defp evaluate_check(_, _, _), do: {:missing, "sedr"}

  defp range(value, lo, hi, _) when is_number(value),
    do: {value >= lo and value <= hi, %{"minimum" => lo, "maximum" => hi}}

  defp range(_, _, _, reason), do: {:missing, reason}

  # Appendix P, Table P-1. The order is identical across object classes.
  defp minimum_order(p, e) do
    cond do
      p >= 10000 -> 8
      p >= 2000 -> 12
      e <= 0.25 -> if p < 900, do: 36, else: 24
      p < 500 -> 36
      p < 1000 -> 24
      true -> 18
    end
  end

  # Upper-inclusive EDR bins, with the period-dependent branch of Figure P-4.
  defp bounds(v, e, t) when v <= 0.0006 do
    cond do
      v > 1.0e-7 and not is_number(e) -> nil
      v > 1.0e-7 and e <= 0.25 -> {3.5, 18}
      is_number(t) -> {14, min(30, max(14, 0.0098 * t + 14.009))}
      true -> nil
    end
  end

  defp bounds(v, _, _) when v <= 0.001, do: {1.5, 17}
  defp bounds(v, _, _) when v <= 0.0015, do: {1.5, 15}
  defp bounds(v, _, _) when v <= 0.002, do: {1.5, 14}
  defp bounds(v, _, _) when v <= 0.003, do: {1.5, 12}
  defp bounds(v, _, _) when v <= 0.006, do: {1.25, 11}
  defp bounds(v, _, _) when v <= 0.009, do: {1.25, 10}
  defp bounds(v, _, _) when v <= 0.05, do: {1.25, 8}
  defp bounds(_, _, _), do: {1.25, 7}
end
