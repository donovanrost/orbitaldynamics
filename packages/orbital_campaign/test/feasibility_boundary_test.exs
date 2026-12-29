defmodule Orbital.Campaign.FeasibilityBoundaryTest do
  use ExUnit.Case, async: true
  alias Orbital.Campaign.Planner.{HardFeasibility, LocalSearchSupport}
  alias Orbital.Link.{DownlinkLinkBudget, PassCapacity, PassExample}
  alias Orbital.Resources.ResourceStateTrace

  @wide 9_007_199_254_740_992

  setup do
    [a | _] = LocalSearchSupport.alternatives()
    config = LocalSearchSupport.hard_feasibility(alternatives: [a])
    %{a: a, config: config, c: hd(config["candidates"])}
  end

  defp evaluate(%{a: a, config: config}, candidate) do
    config =
      config
      |> Map.put("candidates", [candidate])
      |> LocalSearchSupport.rebuild_registry(fn entries ->
        link = Map.get(candidate, "downlink_pass_capacity", candidate["downlink_link_budget"])

        entries
        |> put_in([a["id"], "resource_state_trace_id"], candidate["resource_state_trace"]["id"])
        |> put_in(
          [a["id"], "downlink_link_budget_id"],
          (link || candidate["downlink_link_budget"])["id"]
        )
      end)

    HardFeasibility.evaluate(a, HardFeasibility.prepare(config, [a]))
  end

  defp neighbours(x) do
    <<i::64>> = <<x::float>>

    for j <- (i - 1)..(i + 1) do
      <<v::float>> = <<j::64>>
      v
    end
  end

  defp shortfall(c, q, t) do
    Map.put(c, "downlink_threshold", %{
      "metric" => "shortfall_mb",
      "operator" => "less_than_or_equal",
      "threshold" => t,
      "required_volume_mb" => q
    })
  end

  test "inclusive comparisons on adjacent binary64 values", %{c: c} = ctx do
    for {key, value, candidate, expected} <- [
          {"resource_threshold", 0.8, c, [true, true, false]},
          {"downlink_threshold", 0.75,
           put_in(c, ["downlink_threshold", "required_volume_mb"], 10), [true, true, false]},
          {"downlink_threshold", 2.5, shortfall(c, 10, 0), [false, true, true]}
        ] do
      assert Enum.map(neighbours(value), fn t ->
               evaluate(ctx, put_in(candidate, [key, "threshold"], t))["eligible"]
             end) == expected
    end
  end

  test "integer budget validates and preserves the VM shortfall term", %{c: c} = ctx do
    contact =
      PassExample.contact()
      |> Map.merge(%{
        "starts_at_s" => 100.0,
        "ends_at_s" => 228.0,
        "source_window_id" => "access_1",
        "source_window_revision" => "window-r7"
      })

    budget = DownlinkLinkBudget.build(contact, LocalSearchSupport.downlink_parameters("revision"))
    core = budget |> Map.delete("id") |> put_in(["derived", "supported_volume_mb"], 8)
    budget = Map.put(core, "id", DownlinkLinkBudget.artifact_id(core))
    assert :ok == DownlinkLinkBudget.validate_artifact(budget)
    c = Map.put(c, "downlink_link_budget", budget)

    for q <- [7, 8, 9, @wide - 1, @wide, @wide + 1, Integer.pow(2, 100)],
        t <- [0, @wide - 1, @wide, @wide + 1] do
      row = List.last(evaluate(ctx, shortfall(c, q, t))["threshold_evaluations"])
      actual = max(q - 8, 0.0)
      assert row["actual"] === actual
      assert row["supported_volume_mb"] === 8
      assert row["status"] == "pass" == actual <= t
    end
  end

  test "overflow and missing operator clear link binding, nil differs from omission",
       %{c: c} = ctx do
    <<tiny::float>> = <<1::64>>

    for candidate <- [
          put_in(c, ["downlink_threshold", "required_volume_mb"], tiny),
          update_in(c, ["downlink_threshold"], &Map.drop(&1, ["metric", "operator"]))
        ] do
      result = evaluate(ctx, candidate)
      assert result["blocker_reasons"] == ["malformed_downlink_link_budget"]
      assert result["evidence_bindings"]["downlink_link_budget"] == nil
    end

    assert evaluate(ctx, Map.delete(c, "downlink_threshold"))["blocker_reasons"] == [
             "missing_downlink_threshold"
           ]

    assert evaluate(ctx, Map.put(c, "downlink_threshold", nil))["blocker_reasons"] == [
             "malformed_downlink_threshold"
           ]

    assert evaluate(ctx, Map.put(c, "downlink_pass_capacity", nil))["blocker_reasons"] == [
             "malformed_downlink_link_budget"
           ]
  end

  test "pass key takes precedence and uses decimal MB", %{c: c} = ctx do
    pass =
      PassCapacity.build(
        PassExample.contact(),
        PassCapacity.prepare(PassExample.declaration(), PassExample.policy()),
        fn _ -> PassExample.geometry(100, 45) end,
        PassExample.source(),
        PassExample.controls()
      )

    result = evaluate(ctx, Map.put(c, "downlink_pass_capacity", pass))
    assert result["eligible"]
    row = List.last(result["threshold_evaluations"])
    assert row["source_contract"] == "downlink_pass_capacity.v1"
    assert row["supported_volume_mb"] == 598 * 4_000_000 / 8_000_000
  end

  test "integer pass bits on both sides of the binary64 consecutive range", %{c: c} = ctx do
    # Synthetic long contacts exercise the numeric boundary with just two samples.
    for seconds <- [2_251_799_813, 2_251_799_814] do
      pass =
        PassCapacity.build(
          Map.put(PassExample.contact(), "ends_at_s", seconds + 2),
          PassCapacity.prepare(PassExample.declaration(), PassExample.policy()),
          fn _ -> PassExample.geometry(100, 45) end,
          PassExample.source(),
          Map.put(PassExample.controls(), "max_step_s", seconds + 2)
        )

      bits = seconds * 4_000_000
      assert pass["supported_bits"] == bits
      core = pass |> Map.delete("id") |> Map.put("supported_bits", bits)

      pass =
        Map.put(
          core,
          "id",
          "downlink_pass_capacity:" <> Orbital.Artifact.Encoding.content_digest(core)
        )

      result = evaluate(ctx, Map.put(c, "downlink_pass_capacity", pass))
      assert result["eligible"]

      assert List.last(result["threshold_evaluations"])["supported_volume_mb"] ===
               bits / 8_000_000
    end
  end

  test "large mixed thresholds retain exact comparison and tiny ratios remain measurable",
       %{c: c} = ctx do
    for q <- [@wide + 10, Integer.pow(2, 65) - 2049, 1.7976931348623157e308],
        t <- [@wide - 1, @wide + 1] do
      row = List.last(evaluate(ctx, shortfall(c, q, t))["threshold_evaluations"])
      expected = q - 7.5
      assert row["actual"] === expected
      assert row["status"] == if(expected <= t, do: "pass", else: "fail")
    end

    config = put_in(c, ["downlink_threshold", "required_volume_mb"], 1.7976931348623157e308)

    assert List.last(evaluate(ctx, config)["threshold_evaluations"])["actual"] ===
             7.5 / 1.7976931348623157e308
  end

  test "depletion before recovery precedes the spacecraft blocker", %{c: c} = ctx do
    activities =
      for {i, used, generated} <- [{1, 80, 0}, {2, 0, 80}] do
        %{
          id: "row_#{i}",
          type: "observe",
          starts_at_s: i,
          resource_effects: %{
            energy_consumed_wh: used,
            energy_generated_wh: generated,
            data_stored_mb: 0,
            data_removed_mb: 0
          }
        }
      end

    trace =
      ResourceStateTrace.trace(
        activities,
        %{LocalSearchSupport.initial_resource_summary() | spacecraft_id: "other"},
        provenance: %{resource_state_trace_revision: "r1"}
      )

    assert trace["final_state"]["battery_state_of_charge"] == 0.8
    result = evaluate(ctx, Map.put(c, "resource_state_trace", trace))

    assert result["blocker_reasons"] == [
             "resource_threshold_not_met",
             "candidate_evidence_spacecraft_mismatch"
           ]

    assert hd(result["threshold_evaluations"])["actual"] == 0.0
  end

  test "duplicate evidence precedes unknown IDs and excessive evidence fails before either", %{
    c: c,
    a: a,
    config: config
  } do
    bad = Map.put(c, "alternative_id", "unknown")

    for {rows, message} <- [
          {[bad, bad], ~r/duplicate candidate/},
          {[bad], ~r/unknown alternative/},
          {List.duplicate(c, 2048), ~r/JSON safety limits/}
        ] do
      assert_raise ArgumentError, message, fn ->
        HardFeasibility.prepare(Map.put(config, "candidates", rows), [a])
      end
    end
  end

  test "the earliest scored alternative raises after every score callback" do
    alias Orbital.Optimization.{LocalSearch, Search.Local}
    opts = [steps: %{x: 1}, id_prefix: "probe"]
    alternatives = Local.neighborhood(%{x: 0}, opts)["alternatives"]
    config = LocalSearchSupport.hard_feasibility(alternatives: alternatives)
    rows = Enum.map(config["candidates"], fn row -> Map.put(row, row["alternative_id"], true) end)
    bad = Map.put(config, "candidates", Enum.reverse(rows))

    score = fn p ->
      send(self(), {:score, p})
      %{constant: 1}
    end

    assert_raise ArgumentError, ~r/unsupported field probe:seed/, fn ->
      LocalSearch.explainable(%{x: 0}, score, [feasibility: {HardFeasibility, bad}] ++ opts)
    end

    for a <- alternatives do
      assert_received {:score, params}
      assert params === a["parameters"]
    end

    refute_received {:score, _}

    result =
      LocalSearch.explainable(
        %{x: 0},
        fn _ -> %{constant: 1} end,
        [feasibility: {HardFeasibility, config}] ++ opts
      )

    assert result["selected_id"] == "probe:seed"
  end

  test "the first equal SOC retains its original term", %{c: c} = ctx do
    for {initial, final} <- [{0, 0.0}, {0.0, 0}, {-0.0, 0.0}, {1, 1.0}] do
      summary = %{
        LocalSearchSupport.initial_resource_summary()
        | battery_energy_used_wh: if(initial == 1, do: 0, else: 100)
      }

      core =
        ResourceStateTrace.trace([], summary, provenance: %{resource_state_trace_revision: "r1"})
        |> Map.delete("id")
        |> put_in(["initial_state", "battery_state_of_charge"], initial)
        |> put_in(["final_state", "battery_state_of_charge"], final)

      trace = Map.put(core, "id", ResourceStateTrace.artifact_id(core))
      row = hd(evaluate(ctx, Map.put(c, "resource_state_trace", trace))["threshold_evaluations"])
      assert row["actual"] === initial
    end
  end
end
