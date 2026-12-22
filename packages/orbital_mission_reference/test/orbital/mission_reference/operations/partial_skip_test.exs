defmodule Orbital.MissionReference.Operations.PartialSkipTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.MissionReference.Operations.Execution
  alias Orbital.MissionReference.PlanRevision.{Advance, Reference}

  setup_all do
    [mission, study, script] =
      for name <- ~w(reference planning scenario),
          do: ReferenceMission.load!("priv/studies/operations_loop_#{name}.json")

    [first, step | _] = script["steps"]

    parent =
      Reference.revise!(Reference.create!(mission, study), first["change"]).revised_snapshot

    %{parent: parent, step: %{step | "energy_losses_wh" => %{}}}
  end

  test "a skip leaves other spacecraft's motion and resource evidence intact", %{
    parent: parent,
    step: step
  } do
    for {t, skip, unaffected} <- [
          {820_497_960, "early-2", ~w(demo-1 demo-3)},
          {820_497_800, "early-3", ~w(demo-1 demo-2)}
        ] do
      step = %{step | "as_of_s" => t}
      replay = Execution.run!(parent, %{step | "not_executed_request_ids" => [skip]})
      accepted = Advance.accept!(parent, replay.update)
      assert accepted.review["status"] == "execution_checkpoint_accepted"

      if t == 820_497_960 do
        assert Advance.accept!(parent, Map.delete(replay.update, "motion_source_snapshot_id")).review[
                 "status"
               ] == "in_progress_motion_unconfirmed"

        assert Enum.any?(accepted.review["protected_activities"], &(&1["request_id"] == "late-1"))
      end

      control = Execution.run!(parent, %{step | "not_executed_request_ids" => []})

      for id <- unaffected do
        assert evidence(replay, id) == evidence(control, id)
      end
    end
  end

  test "separate skipped runs retain an inherited maneuver and rejoin only after service starts",
       %{parent: parent} do
    alias Orbital.MissionReference.PlanRevision.{SkipScope, MotionHistory}
    t = 820_497_960
    prefix = MotionHistory.future(parent, t)["assets"]["demo-3"]["committed"]
    assert is_map(prefix)
    stop = prefix["ends_at_s"]

    acts =
      for {id, offset} <- Enum.with_index(~w(a b c d e), 1) do
        %{
          "asset_id" => "demo-3",
          "request_id" => id,
          "starts_at_s" => stop + offset * 20,
          "ends_at_s" => stop + offset * 20 + 10
        }
      end

    study =
      parent["payload"]["inputs"]["study"]
      |> put_in(["horizon", "starts_at_s"], t)
      |> Map.put("saved_motion", %{"assets" => %{"demo-3" => %{"committed" => prefix}}})

    model =
      parent
      |> put_in(["payload", "inputs", "study"], study)
      |> put_in(["payload", "report", "activities"], acts)

    scope = SkipScope.derive(model, stop + 100, ~w(a b d))

    assert scope["demo-3"]["windows"] == [
             %{
               "starts_at_s" => stop,
               "ends_at_s" => stop + 60,
               "reconverges_at_request_id" => "c"
             },
             %{
               "starts_at_s" => stop + 70,
               "ends_at_s" => stop + 100,
               "reconverges_at_request_id" => :null
             }
           ]

    assert SkipScope.recovered?(scope, "demo-3")
    refute SkipScope.recovered?(SkipScope.derive(model, stop + 101, ~w(a b d)), "demo-3")
  end

  test "every spacecraft can recover without confirming a discarded parent maneuver", %{
    parent: parent,
    step: step
  } do
    step = %{
      step
      | "as_of_s" => 820_497_960,
        "not_executed_request_ids" => ~w(early-1 early-2 early-3)
    }

    replay = Execution.run!(parent, step)
    refute Map.has_key?(replay.update, "motion_source_snapshot_id")

    assert Advance.accept!(parent, replay.update).review["status"] ==
             "execution_checkpoint_accepted"
  end

  defp evidence(replay, id) do
    p = replay.snapshot["payload"]
    planning = p["report"]["attitude_planning"]

    [
      p["inputs"]["study"]["saved_motion"]["assets"][id],
      Enum.filter(planning["transitions"], &(&1["asset_id"] == id)),
      planning["horizon_coverage"]["assets"][id],
      planning["resource_feasibility"]["assets"][id],
      Enum.filter(p["report"]["activities"], &(&1["asset_id"] == id))
      |> Enum.map(& &1["attitude_profile"]),
      replay.predicted_assets[id],
      replay.update["assets"][id]
    ]
    |> :json.encode()
    |> IO.iodata_to_binary()
  end
end
