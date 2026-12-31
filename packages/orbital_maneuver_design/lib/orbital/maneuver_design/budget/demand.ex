defmodule Orbital.ManeuverDesign.Budget.Demand do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  import Orbital.ManeuverDesign.PropellantMath, only: [close?: 2]
  alias Orbital.ManeuverDesign.PlanSpec
  alias Orbital.Propulsion

  defstruct [:index, :fields, :key, :stale_mass, :before, :cost]

  # Replay can stop before the first decoding error. Retain the checks that
  # precede that error on the same burn, even when its cost cannot be decoded.
  def decode(system, entries), do: decode(system, entries, 0, [])

  defp decode(_, [], _, rows), do: {Enum.reverse(rows), nil}

  defp decode(system, [entry | rest], index, rows) do
    case decode_entry(system, entry, index, rows) do
      {:ok, next} -> decode(system, rest, index + 1, next)
      {:error, prefix, pending} -> {Enum.reverse(prefix), pending}
    end
  end

  defp decode_entry(system, entry, index, rows) do
    check(
      is_map(entry) and not is_struct(entry) and
        Enum.all?(~w(mode category phase), &text?(entry[&1])),
      :invalid_entry
    )

    point = system.modes[entry["mode"]]
    check(point != nil, :unknown_mode)
    window = entry["window_s"]
    check(is_nil(window) or (is_number(window) and window > 0), :invalid_duty_window)

    if window, do: binary64(window)

    Enum.reduce_while(expand(entry, point), {:ok, rows}, fn raw, {:ok, prefix} ->
      fields = Map.take(raw, ~w(mode category phase source window_s))
      demand = %__MODULE__{index: index, fields: fields}

      case decode_row(raw, point, demand) do
        {:ok, row} -> {:cont, {:ok, [row | prefix]}}
        {:error, pending} -> {:halt, {:error, prefix, pending}}
      end
    end)
  catch
    {:budget_error, reason} -> {:error, rows, {index, nil, nil, reason}}
  end

  defp expand(%{"plan" => plan} = entry, point) do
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

    fields = entry |> Map.drop(["plan"]) |> Map.put("source", source)

    plan["burns"]
    |> Enum.sort_by(&{&1["epoch"]["seconds"], &1["epoch"]["femtoseconds"]})
    |> Stream.map(&Map.put(fields, "burn", &1))
  rescue
    # A malformed plan may fail spec traversal or JSON encoding, even if
    # replay will never reach this entry.
    _ in [ArgumentError, FunctionClauseError, KeyError, ArithmeticError, Protocol.UndefinedError] ->
      throw({:budget_error, :invalid_plan})
  end

  defp expand(entry, _) do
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

  defp decode_row(%{"burn" => b}, point, demand) do
    key = {b["epoch"], b["id"]}
    row = %{demand | key: key, fields: Map.put(demand.fields, "burn_id", b["id"])}

    guarded(row, fn ->
      dv = nonnegative(b["delta_v_magnitude_km_s"]) * 1000
      before = nonnegative(b["mass_before_kg"])
      used = nonnegative(b["propellant_used_kg"])
      row = %{row | before: before}

      if b["type"] == "finite_burn" do
        finite = %{row | stale_mass: before}

        guarded(finite, fn ->
          check(
            close?(b["thrust_n"], point.thrust_n) and close?(b["isp_s"], point.isp_s),
            :engine_mismatch
          )

          duration = nonnegative(b["duration_s"])
          consumed = duration * point.mass_flow_kg_s
          after_mass = nonnegative(b["mass_after_kg"])
          exhaust = point.isp_s * Propulsion.g0()

          check(
            before > 0 and after_mass > 0 and duration > 0 and close?(used, consumed) and
              close?(before - after_mass, consumed) and
              close?(dv, exhaust * :math.log(before / after_mass)),
            :invalid_burn_mass
          )

          {:ok, %{finite | cost: {:finite, dv, duration}}}
        end)
      else
        check(b["type"] == "impulsive_burn", :invalid_burn_type)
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

        {:ok, %{row | cost: {:impulse, dv}}}
      end
    end)
  end

  defp decode_row(entry, _, demand) do
    guarded(demand, fn ->
      check(text?(entry["source"]), :missing_allocation_source)
      measures = Map.take(entry, ~w(delta_v_m_s count rate_m_s_per_year propellant_kg))
      check(map_size(measures) == 1, :ambiguous_allocation)
      margin = entry["margin"]

      {kind, value} =
        case margin do
          nil ->
            {nil, 0.0}

          %{"kind" => kind, "value" => v, "source" => s} ->
            check(text?(s), :missing_margin_source)
            {kind, nonnegative(v)}

          _ ->
            throw({:budget_error, :invalid_margin})
        end

      measure =
        case measures do
          %{"delta_v_m_s" => v} ->
            {:dv, nonnegative(v), 1.0}

          %{"count" => n} ->
            check(is_integer(n) and n >= 0, :invalid_count)
            {:count, binary64(n), nonnegative(entry["each_m_s"])}

          %{"rate_m_s_per_year" => v} ->
            {:rate, nonnegative(v), nonnegative(entry["years"])}

          %{"propellant_kg" => v} ->
            {:mass, nonnegative(v), 1.0}
        end

      metric = elem(measure, 0)

      margin =
        case {kind, metric} do
          {nil, _} -> :none
          {"count_factor", :count} when value >= 1 -> :count_factor
          {"delta_v_fraction", m} when m != :mass -> :delta_v_fraction
          {"propellant_fraction", _} -> :propellant_fraction
          _ -> throw({:budget_error, :invalid_margin})
        end

      allocation =
        Map.take(
          entry,
          ~w(delta_v_m_s count each_m_s rate_m_s_per_year years propellant_kg margin)
        )

      {:ok,
       %{
         demand
         | fields: Map.put(demand.fields, "allocation", allocation),
           cost: {:allocation, measure, margin, value}
       }}
    end)
  end

  defp guarded(row, decode) do
    decode.()
  rescue
    ArithmeticError -> {:error, {row.index, row.key, row.stale_mass, :invalid_quantity}}
  catch
    {:budget_error, reason} -> {:error, {row.index, row.key, row.stale_mass, reason}}
  end

  defp text?(s), do: is_binary(s) and String.trim(s) != ""
  defp nonnegative(n) when is_number(n) and n >= 0, do: binary64(n)
  defp nonnegative(_), do: throw({:budget_error, :invalid_quantity})

  defp binary64(n) do
    n * 1.0
  rescue
    ArithmeticError -> throw({:budget_error, :invalid_quantity})
  end

  defp check(true, _), do: :ok
  defp check(false, reason), do: throw({:budget_error, reason})
end
