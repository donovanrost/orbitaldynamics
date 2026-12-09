defmodule Orbital.Evidence.TrajectoryComparisonTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Catalog
  alias Orbital.Evidence.TrajectoryComparison, as: C
  alias Orbital.Evidence.ExternalTruth.{ItrfMissionBaseline, OrekitJ2DragEnvelope}

  @coordinates C.coordinates("EME2000", "UTC", "2024-04-12T12:00:00")
  @policy C.policy("Matched Cartesian states.", %{"position_norm" => 5, "velocity_norm" => 1})
  @reference [{0, [100, 0, 0], [0, 2, 0]}, {1, [100, 0, 0], [0, 2, 0]}]

  defp compare(rows, coordinates \\ @coordinates) do
    C.compare(
      "test",
      %{coordinates: @coordinates, rows: @reference},
      %{coordinates: coordinates, rows: rows},
      %{"model" => "test"},
      @policy,
      ric: true
    )
  end

  test "position norms, worst epoch, RMS and absolute frozen-chief RIC components" do
    assert {:ok, c} = compare([hd(@reference), {1, [103, -4, 0], [0, 2, 0]}])
    assert c["status"] == "pass"
    q = c["quantities"]
    assert q["position_norm"]["count"] == 2
    assert q["position_norm"]["max"] == 5
    assert q["position_norm"]["worst_epoch_s"] == 1
    assert q["position_norm"]["margin"] == 1
    assert q["position_norm"]["rms"] == :math.sqrt(12.5)
    assert q["position_component"]["max"] == 4
    assert Enum.map(~w(radial in_track cross_track), &q[&1]["max"]) == [3, 4, 0]
    assert q["in_track"]["status"] == "diagnostic"
    assert {:ok, %{"status" => "fail"}} = compare([hd(@reference), {1, [103, -4, 1], [0, 2, 0]}])
  end

  test "inclined chief projects displacement onto a tilted orthonormal triad" do
    # R=(3,4,0)/5, N=(4,-3,5)/sqrt(50), I=N cross R.
    ref = %{coordinates: @coordinates, rows: [{0, [3, 4, 0], [-4, 3, 5]}]}
    obs = %{ref | rows: [{0, [5, 3, 4], [-4, 3, 5]}]}
    {:ok, result} = C.compare("inclined", ref, obs, %{"model" => "test"}, @policy, ric: true)
    q = result["quantities"]
    assert_in_delta q["radial"]["max"], 0.4, 1.0e-12
    assert_in_delta q["in_track"]["max"], 9 / :math.sqrt(50), 1.0e-12
    assert_in_delta q["cross_track"]["max"], 31 / :math.sqrt(50), 1.0e-12
  end

  test "coarse propagation breaches the integration budget while the isolated frame check passes" do
    assert {:error, r} = ItrfMissionBaseline.verify(step_s: 60)
    statuses = Map.new(r["cases"], &{&1["id"], &1["status"]})
    assert %{"propagation" => "fail", "frame_only" => "pass", "end_to_end" => "fail"} = statuses
    assert {:ok, _} = Catalog.validate(r)

    for invalid <- [0, -1, 7, nil] do
      assert {:error, {:invalid_integrator_step, ^invalid}} =
               ItrfMissionBaseline.verify(step_s: invalid)
    end
  end

  test "coordinate and epoch mismatches fail before a summary is emitted" do
    for {field, other} <- %{
          "frame" => "ITRF",
          "time_scale" => "TAI",
          "position_unit" => "km",
          "epoch_origin" => "yesterday"
        } do
      assert {:error, :coordinate_mismatch} =
               compare(@reference, Map.put(@coordinates, field, other))
    end

    assert {:error, :sample_mismatch} = compare(tl(@reference) |> Enum.map(&put_elem(&1, 0, 0)))
    assert {:error, :sample_mismatch} = compare(@reference ++ [{2, [1, 0, 0], [0, 1, 0]}])

    assert {:error, {:epoch_mismatch, 1, 1.000001}} =
             compare([hd(@reference), {1.000001, [100, 0, 0], [0, 2, 0]}])

    assert {:error, :invalid_policy} =
             C.validate_policy(put_in(@policy, ["limits", "position_norm", "unit"], "km"))
  end

  test "physical ITRF and station evidence passes with EOP and fails without observed orientation" do
    assert {:ok, r} = ItrfMissionBaseline.verify()
    assert {:ok, _} = Catalog.validate(r)
    assert Enum.map(r["cases"], & &1["id"]) == ~w(propagation frame_only end_to_end station)
    assert Enum.all?(r["cases"], &(&1["status"] == "pass"))
    assert {:error, control} = ItrfMissionBaseline.verify(zero_eop: true)
    assert {:ok, _} = Catalog.validate(control)
    [prop, frame | _] = control["cases"]
    assert prop["status"] == "pass"
    assert frame["quantities"]["position_norm"]["max"] > 10
    assert frame["quantities"]["velocity_norm"]["max"] > 0.01
    assert {:error, _} = Catalog.validate(Map.put(control, "status", "pass"))

    assert {:error, _} =
             Catalog.validate(
               put_in(r, ["cases", Access.at(0), "quantities", "position_norm", "max_ratio"], 999)
             )
  end

  test "a growing bound separates the limiting ratio from the raw peak" do
    reference = %{coordinates: @coordinates, rows: [{0, 0, 0}, {10, 0, 0}]}
    observed = %{reference | rows: [{0, 2, 0}, {10, 5, 0}]}

    policy = %{
      "kind" => "linear_in_elapsed_time",
      "origin_s" => 0,
      "rationale" => "Short elapsed-time budget",
      "limits" => %{
        "range" => %{"floor" => 1, "rate" => 1, "unit" => "m", "rate_unit" => "m/s"},
        "elevation" => %{"floor" => 0, "rate" => 0, "unit" => "deg", "rate_unit" => "deg/s"}
      }
    }

    run = fn p -> C.compare("station", reference, observed, %{}, p, version: 2) end

    assert {:ok, %{"status" => "fail", "quantities" => %{"range" => q, "elevation" => e}}} =
             run.(policy)

    assert %{
             "worst_epoch_s" => 10,
             "max" => 5,
             "limiting_epoch_s" => 0,
             "limiting_residual" => 2,
             "limiting_bound" => 1,
             "max_ratio" => 2.0
           } = q

    assert e["status"] == "pass"
    assert e["max_ratio"] == 0

    assert {:ok, %{"quantities" => %{"range" => %{"status" => "fail", "max_ratio" => nil}}}} =
             run.(put_in(policy, ["limits", "range", "floor"], 0))

    for field <- ~w(floor rate) do
      assert {:error, :invalid_policy} = run.(put_in(policy, ["limits", "range", field], -1))
    end

    for field <- ~w(unit rate_unit) do
      assert {:error, :invalid_policy} =
               run.(update_in(policy, ["limits", "range"], &Map.delete(&1, field)))
    end

    assert {:error, :before_policy_origin} = run.(Map.put(policy, "origin_s", 1))
  end

  test "the two-hour combined budget covers the growing propagation and constant orientation budgets" do
    for step <- [10, 5] do
      {:ok, %{"cases" => [prop, frame, combined, _]}} = ItrfMissionBaseline.verify(step_s: step)

      for q <- ~w(position_norm velocity_norm) do
        limit = prop["policy"]["limits"][q]
        assert prop["quantities"][q]["count"] == 25
        assert prop["quantities"][q]["max_ratio"] <= 1

        assert combined["policy"]["limits"][q]["bound"] >=
                 limit["floor"] + 7200 * limit["rate"] + frame["policy"]["limits"][q]["bound"]
      end
    end
  end

  test "the matched envelope comparison emits its policy and run parameters for every case" do
    assert {:ok, observations} = OrekitJ2DragEnvelope.observations()
    assert {:ok, legacy} = OrekitJ2DragEnvelope.compare_observations(observations)
    assert {:ok, r} = OrekitJ2DragEnvelope.trajectory_comparison(observations: observations)
    assert {:ok, _} = Catalog.validate(r)
    assert length(r["cases"]) == 8

    for c <- r["cases"] do
      prefix = "case.#{c["id"]}.state."
      checks = Enum.filter(legacy["checks"], &String.starts_with?(&1["field"], prefix))
      assert length(checks) == 75
      assert c["status"] == C.overall(checks)
      assert c["quantities"]["position_component"]["count"] == 25
      assert c["policy"]["limits"]["position_component"]["bound"] == 0.01
      assert c["run"]["parameters"]["integrator_step_s"] in [5.0, 10.0, 15.0, 20.0, 30.0]
    end

    mutated =
      update_in(
        observations,
        [:cases, Access.at(2), :states, Access.at(12), :position_m, Access.at(0)],
        &(&1 + 0.02)
      )

    assert {:error, failed} = OrekitJ2DragEnvelope.trajectory_comparison(observations: mutated)
    assert {:ok, _} = Catalog.validate(failed)

    assert Enum.map(Enum.filter(failed["cases"], &(&1["status"] == "fail")), & &1["id"]) ==
             [Enum.at(observations.cases, 2).id]
  end
end
