defmodule Orbital.Resources.ShadowStudy do
  @moduledoc false
  import ExUnit.Assertions
  alias Orbital.Activity
  alias Orbital.Activity.Lifecycle
  alias Orbital.Resources.ResourceStateTrace

  @numeric ~w(battery recorder pointing)
  @discrete ~w(mode payload approval floor suppressed conditions)
  @channels @numeric ++ @discrete
  @order ~w(inhibit defer execute)
  @admission ~w(capacity_exceeded input_malformed version_mismatch authority_missing
    authorization_conflict ledger_unknown constraint_conflict)
  @inhibits @admission ++ ~w(already_recommended clock_unknown
    authority_revoked authority_expired lease_lapsed too_late discrete_unknown not_approved
    mode_not_nominal payload_unavailable activity_suppressed precondition_blocked review_required)
  @defers ~w(window_not_open battery_unknown recorder_unknown pointing_unknown
    battery_shortfall recorder_shortfall pointing_insufficient tracking_insufficient)
  @codes @inhibits ++ @defers ++ ["ready"]

  def codes, do: @codes
  def channels, do: @channels
  def rank(value), do: Enum.find_index(@order, &(&1 == value))

  def ground(c),
    do: Enum.min_by([c["gate"], tracking(c), preconditions(c), resources(c)], &rank/1)

  defp tracking(c) do
    if c["truth"]["tracking"] < c["grant"]["tracking"], do: "execute", else: "defer"
  end

  def load do
    data =
      File.read!(Path.expand("../fixtures/shadow_observation/cases.json", __DIR__))
      |> JSON.decode!()

    {Enum.map(data["cases"], &expand(&1, data["defaults"])), data["sequences"]}
  end

  defp expand(row, defaults) do
    inputs =
      Map.new(defaults, fn {key, initial} ->
        patch = Map.get(row, key, %{})
        assert Map.drop(patch, Map.keys(initial)) == %{}
        {key, Map.merge(initial, patch)}
      end)

    truth = inputs["truth"]

    view =
      Enum.reduce(
        ["now" | @numeric],
        Map.merge(Map.delete(truth, "tracking"), %{
          "horizon" => 150_000_000_000,
          "error" => 0,
          "speed" => 0,
          "growth" => 0
        }),
        fn k, acc ->
          Map.put(acc, k, [truth[k], truth[k]])
        end
      )

    samples = Map.new(@channels, &{&1, truth["now"] - 1_000_000_000})

    row
    |> Map.merge(inputs)
    |> Map.put("view", Map.merge(view, Map.get(row, "view", %{})))
    |> Map.put("samples", Map.merge(samples, Map.get(row, "samples", %{})))
  end

  defp preconditions(c) do
    t = c["truth"]
    g = c["grant"]
    [status, approval] = t["approval"]
    assert status in Lifecycle.activity_statuses(:string)
    assert approval in Lifecycle.approval_statuses(:string)

    activity =
      Activity.observe!(g["activity"], 0, g["duration"] / 1.0e9, g["target"],
        status: status,
        approval_status: approval,
        payload_available: t["payload"],
        spacecraft_available: t["conditions"] != "blocked",
        degraded: t["conditions"] == "review_required",
        suppressed_activity_types: if(t["suppressed"], do: [:observe], else: [])
      )

    summary = Activity.precondition_summary(activity)

    if summary["precondition_status"] == "clear" and t["approval"] == ["approved", "approved"],
      do: "execute",
      else: "inhibit"
  end

  defp resources(c) do
    %{"grant" => g, "params" => p, "truth" => t} = c

    initial = %{
      spacecraft_id: g["spacecraft"],
      battery_capacity_wh: p["battery_capacity"] / 1000,
      battery_energy_used_wh: (p["battery_capacity"] - t["battery"]) / 1000,
      storage_capacity_mb: p["capacity"] / 1.0e6,
      storage_used_mb: t["recorder"] / 1.0e6
    }

    row = %{
      id: g["activity"],
      type: g["type"],
      start_s: 0,
      end_s: g["duration"] / 1.0e9,
      resource_effects: %{
        energy_consumed_wh: g["energy"] / 1000,
        energy_generated_wh: 0,
        data_stored_mb: g["data"] / 1.0e6,
        data_removed_mb: 0
      }
    }

    trace = ResourceStateTrace.trace([row], initial)
    assert trace["model"] == g["model"]
    assert [%{"effect_status" => "applied", "limit_evidence" => e}] = trace["trace_rows"]
    battery = e["unconstrained_battery_energy_remaining_wh"] * 1000
    free = p["capacity"] - e["unconstrained_recorder_used_mb"] * 1.0e6
    assert_in_delta battery, t["battery"] - g["energy"], 0.001
    assert_in_delta free, p["capacity"] - t["recorder"] - g["data"], 0.001

    if trace["violation_types"] != [] or
         round(battery) < max(g["battery_reserve"], p["battery_floor"]) or
         round(free) < max(g["free_reserve"], p["free_floor"]), do: "defer", else: "execute"
  end
end
