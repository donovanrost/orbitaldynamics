defmodule Orbital.ManeuverDesign.Budget.Demand do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  import Orbital.ManeuverDesign.PropellantMath, only: [close?: 2, propellant: 3]
  alias Orbital.ManeuverDesign.PlanSpec
  alias Orbital.Propulsion

  def expand(%{"plan" => plan} = entry, point) do
    valid =
      case plan do
        %{"schema_contract" => "station_keeping_plan.v1"} ->
          Orbital.ManeuverDesign.StationKeepingSpec.issues(plan) == []

        %{} ->
          PlanSpec.issues(plan) == [] and plan["burns"] != []

        _ ->
          false
      end

    check(valid, :invalid_plan)

    check(
      Map.keys(entry) -- ~w(mode category phase source plan plan_sha256 window_s margin) == [],
      :invalid_plan_entry
    )

    provenance = Map.get(plan, "engine")

    check(
      is_nil(provenance) or
        (provenance["mode"] == point.mode and provenance["system_digest"] == point.system_digest),
      :engine_mismatch
    )

    digest = Encoding.content_digest(plan)
    check(Map.get(entry, "plan_sha256", digest) == digest, :plan_digest_mismatch)
    check(not Map.has_key?(entry, "margin"), :plan_margin_unsupported)

    source =
      %{"plan_sha256" => digest, "problem_fingerprint" => plan["problem_fingerprint"]}
      |> Map.merge(Map.take(plan, ~w(impulsive_seed_delta_v_km_s delta_v_above_seed_km_s)))

    for burn <-
          Enum.sort_by(plan["burns"], &{&1["epoch"]["seconds"], &1["epoch"]["femtoseconds"]}),
        do: Map.merge(Map.drop(entry, ["plan"]), %{"source" => source, "burn" => burn})
  end

  def expand(entry, _) do
    allowed =
      ~w(mode category phase source delta_v_m_s count each_m_s rate_m_s_per_year years propellant_kg window_s margin)

    check(Map.keys(entry) -- allowed == [], :invalid_allocation)

    check(
      Map.has_key?(entry, "count") == Map.has_key?(entry, "each_m_s") and
        Map.has_key?(entry, "rate_m_s_per_year") == Map.has_key?(entry, "years"),
      :invalid_allocation
    )

    [entry]
  end

  def cost(%{"burn" => b}, point, mass) do
    dv = nonnegative(b["delta_v_magnitude_km_s"]) * 1000
    before = nonnegative(b["mass_before_kg"])
    used = nonnegative(b["propellant_used_kg"])
    exhaust = point.isp_s * Propulsion.g0()

    case b["type"] do
      "finite_burn" ->
        check(abs(before - mass) <= max(0.001, mass * 1.0e-6), :stale_finite_plan)

        check(
          close?(b["thrust_n"], point.thrust_n) and close?(b["isp_s"], point.isp_s),
          :engine_mismatch
        )

        duration = nonnegative(b["duration_s"])
        consumed = duration * point.mass_flow_kg_s
        after_mass = nonnegative(b["mass_after_kg"])

        check(
          before > 0 and after_mass > 0 and duration > 0 and close?(used, consumed) and
            close?(before - after_mass, consumed) and
            close?(dv, exhaust * :math.log(before / after_mass)),
          :invalid_burn_mass
        )

        {dv, dv, consumed, duration, "actual",
         %{"burn_id" => b["id"], "plan_mass_offset_kg" => mass - before}}

      "impulsive_burn" ->
        vector = b["delta_v_km_s"]

        check(
          is_list(vector) and length(vector) == 3 and Enum.all?(vector, &is_number/1) and
            close?(dv, 1000 * :math.sqrt(Enum.sum_by(vector, &(&1 * &1)))),
          :invalid_impulse
        )

        check(
          is_nil(b["isp_s"]) or b["isp_s"] == :null or close?(b["isp_s"], point.isp_s),
          :engine_mismatch
        )

        consumed = propellant(mass, dv, exhaust)

        {dv, dv, consumed, consumed / point.mass_flow_kg_s, "inferred",
         %{"burn_id" => b["id"], "plan_mass_offset_kg" => mass - before}}

      _ ->
        throw({:budget_error, :invalid_burn_type})
    end
  end

  def cost(entry, point, mass) do
    check(text?(entry["source"]), :missing_allocation_source)
    measures = Map.take(entry, ~w(delta_v_m_s count rate_m_s_per_year propellant_kg))
    check(map_size(measures) == 1, :ambiguous_allocation)
    margin = entry["margin"]

    {kind, value} =
      case margin do
        nil ->
          {nil, 0}

        %{"kind" => kind, "value" => v, "source" => s} ->
          check(text?(s), :missing_margin_source)
          {kind, nonnegative(v)}

        _ ->
          throw({:budget_error, :invalid_margin})
      end

    {base, metric} =
      case measures do
        %{"delta_v_m_s" => v} ->
          {nonnegative(v), :dv}

        %{"count" => n} ->
          check(is_integer(n) and n >= 0, :invalid_count)
          {n * nonnegative(entry["each_m_s"]), :count}

        %{"rate_m_s_per_year" => v} ->
          {nonnegative(v) * nonnegative(entry["years"]), :dv}

        %{"propellant_kg" => v} ->
          {nonnegative(v), :mass}
      end

    total =
      case {kind, metric} do
        {nil, _} -> base
        {"count_factor", :count} when value >= 1 -> base * value
        {"delta_v_fraction", m} when m != :mass -> base * (1 + value)
        {"propellant_fraction", _} -> base
        _ -> throw({:budget_error, :invalid_margin})
      end

    extra = %{
      "allocation" =>
        Map.take(
          entry,
          ~w(delta_v_m_s count each_m_s rate_m_s_per_year years propellant_kg margin)
        )
    }

    {base_dv, total_dv, nominal_kg} =
      if metric == :mass do
        {0, 0, base}
      else
        {base, total, propellant(mass, total, point.isp_s * Propulsion.g0())}
      end

    margin_kg = if kind == "propellant_fraction", do: nominal_kg * value, else: 0
    required = nominal_kg + margin_kg

    {base_dv, total_dv, required, required / point.mass_flow_kg_s, "allocation",
     Map.put(extra, "margin_propellant_kg", margin_kg)}
  end

  def text?(s), do: is_binary(s) and String.trim(s) != ""
  def nonnegative(n) when is_number(n) and n >= 0, do: n
  def nonnegative(_), do: throw({:budget_error, :invalid_quantity})
  def check(true, _), do: :ok
  def check(false, reason), do: throw({:budget_error, reason})
end
