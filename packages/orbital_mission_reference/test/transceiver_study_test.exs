defmodule Orbital.MissionReference.TransceiverStudyTest do
  # Avoid overlapping two full-day resource replays on the same schedulers.
  use ExUnit.Case, async: true, group: :fleet_day_replay
  alias Orbital.MissionReference.{Attitude.Reference, TransceiverStudy}

  test "both directions survive planning, verification and recorder replay" do
    {mission, study} = TransceiverStudy.inputs!(1, 12)
    report = Reference.run!(mission, study, TransceiverStudy.options(mission))
    assert :ok = Orbital.MissionReference.ContactReplay.verify!(mission, study, report)
    PortableArtifact.assert_portable({mission, study, report})
    resources = report["attitude_planning"]["resource_feasibility"]
    assert resources["status"] == "supported"
    recorder = Enum.find(resources["assets"]["demo-1"]["models"], &(&1["id"] == "recorder"))
    state = List.last(recorder["levels"])["final_state"]
    directions = Map.new(mission["requests"], &{&1["id"], &1["parameters"]["direction"]})
    counts = Enum.frequencies_by(report["activities"], &Map.fetch!(directions, &1["request_id"]))
    assert %{"receive" => rx, "transmit" => tx} = counts
    assert_in_delta state["generated_bit"], rx * 5_000_000, 0.1
    assert_in_delta state["delivered_bit"], tx * 5_000_000, 0.1
    assert state["lost_bit"] == 0

    assert_in_delta 700_000_000 + state["generated_bit"],
                    state["stored_bit"] + state["downlinked_bit"] + state["delivered_bit"],
                    0.1

    # Repeat one known-feasible transmission without any inventory or
    # receive opportunities. Only a service-only broadcast can still book.
    id =
      Enum.find_value(report["activities"], fn a ->
        if directions[a["request_id"]] == "transmit", do: a["request_id"]
      end)

    tx = Enum.find(mission["requests"], &(&1["id"] == id))

    empty =
      study
      |> put_in(
        ["resources", "assets", "demo-1", Access.at(1), "configuration", "initial_bit"],
        0
      )
      |> put_in(["path_constraints", "assets", "demo-1", "activity_modes"], %{id => "service"})

    for stored <- [true, false] do
      one = %{mission | "requests" => [put_in(tx, ["parameters", "from_storage"], stored)]}

      result =
        Reference.run!(
          one,
          Map.put(empty, "contact_plan", TransceiverStudy.plan(one)),
          TransceiverStudy.options(one)
        )

      assert length(result["activities"]) == if(stored, do: 0, else: 1)
    end
  end
end
