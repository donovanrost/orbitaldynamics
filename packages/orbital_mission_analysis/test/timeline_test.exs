defmodule Orbital.MissionAnalysis.TimelineTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.{TimelineCase, Resource.DataStorage}

  test "mission capacity is bounded before conversion" do
    assert_raise ArgumentError, fn ->
      DataStorage.prepare(nil, nil, TimelineCase.config(9_007_199_254_740_993))
    end
  end

  test "hand integrated recorder intervals" do
    for line <- File.stream!("test/fixtures/timeline.txt"), not String.starts_with?(line, "#") do
      [c, i, w, r, a, b, g, t, d, fill, written, down, delivered, loss, unused, margin] =
        Enum.map(String.split(line), &:json.decode/1)

      {:ok, s, _} = DataStorage.prepare(nil, nil, TimelineCase.config(c, i, w, r))
      input = %{epoch_s: a, phase: "activity", mode: TimelineCase.mode(g, t, d)}
      {:ok, state, result} = DataStorage.step(DataStorage.initial(s), input, b - a, s)

      assert [
               state["stored_bit"],
               state["written_bit"],
               state["downlinked_bit"],
               state["delivered_bit"] || 0,
               state["lost_bit"],
               state["unused_downlink_bit"]
             ] == [fill, written, down, delivered, loss, unused]

      assert Enum.find(result.checks, &(&1.id == "data_storage_capacity")).margin == margin
    end
  end

  test "frozen scalar histories preserve exact terms, digests and callback counts" do
    frozen = File.read!("test/fixtures/timeline.json") |> :json.decode()
    assert TimelineCase.corpus() |> Enum.map(&TimelineCase.freeze/1) === frozen
  end

  test "both report modes dispatch and preserve the terminal inventory and first failure" do
    for compact <- [true, false] do
      args = TimelineCase.inputs(TimelineCase.history(:hand), compact, 0.5)
      {{%{"models" => [model]}, 51}, stages} = TimelineCase.measured(args)
      assert stages["recorder_native_prepared"] == 50
      [level] = model["levels"]
      assert level["evaluated_through_s"] == 25
      assert level["first_issue"]["starts_at_s"] == 10
      assert level["final_state"]["stored_bit"] == 20
      assert level["final_state"]["delivered_bit"] == 21
      assert level["final_state"]["downlinked_bit"] == 10
      assert level["minimum_margins"]["data_storage_delivery"]["margin"] == -2
      assert length(level["samples"]) == if(compact, do: 0, else: 51)
    end
  end

  test "invalid later mode cannot mask an earlier provider failure or budget halt" do
    segments = TimelineCase.history(:hand) ++ [TimelineCase.segment(25, 30, 1, nil, 0)]
    args = TimelineCase.inputs(segments, false, 0.5)
    assert_raise ArgumentError, fn -> TimelineCase.run(args) end

    assert {:resource_evaluation_failed, :interrupted, ctx} =
             catch_throw(TimelineCase.run(List.replace_at(args, 5, &TimelineCase.interrupt/2)))

    assert ctx.resource.evaluations == 7
    limited = List.update_at(args, 6, &put_in(&1.resource.policy.max_evaluations, 3))

    assert {:resource_evaluation_failed, :resource_evaluation_budget_exhausted, ctx} =
             catch_throw(TimelineCase.run(limited))

    assert ctx.resource.evaluations == 3
  end

  test "missing rates stop on the first unknown and never create terminal service" do
    for {g, t, d} <- [{nil, 1, 1}, {:null, 1, 1}, {1, :null, 1}, {1, 1, :null}] do
      args =
        TimelineCase.inputs(
          [TimelineCase.segment(0, 10, 2, 4, 0), TimelineCase.segment(10, 20, g, t, d)],
          true,
          1
        )

      {%{"models" => [model]}, _} = TimelineCase.run(args)
      [level] = model["levels"]
      assert level["final_state"] == :null
      assert level["evaluated_through_s"] == 10

      assert [%{"reason" => "resource_model_unknown", "starts_at_s" => 10}] =
               level["uncovered_intervals"]
    end
  end

  test "large contact table, phase generation, reserve and unavailable read service" do
    contacts = for i <- 0..128, do: TimelineCase.contact(i, i + 1, "c#{i}")

    config =
      Map.merge(TimelineCase.config(20, 8, 6, 0), %{
        "downlink_contacts" => contacts,
        "phase_data_rate_bit_s" => %{"activity" => 1},
        "reserve_bit" => 3
      })

    args = TimelineCase.inputs([TimelineCase.segment(0, 129, 0, 4, 2)], false, 1, config)
    {{%{"models" => [model]}, 130}, stages} = TimelineCase.measured(args)
    assert stages["recorder_native_prepared"] == 128
    assert stages["recorder_small"] == 1
    [level] = model["levels"]
    assert level["final_state"]["delivered_bit"] === 0.0
    assert level["final_state"]["preempted_downlink_bit"] == 1032
    assert level["minimum_margins"]["data_storage_reserve"]["margin"] == -3
    assert level["minimum_margins"]["data_storage_read_rate"]["margin"] == -2
    assert List.last(level["samples"])["metrics"]["contact_id"] == "c128"
  end

  test "a gap or unrepresentable midpoint stays unknown before consuming speculative rows" do
    for edge <- [10.5, 10.000000000000002] do
      first = TimelineCase.segment(0, 10, 1, 1, 0)

      segments =
        if edge == 10.5 do
          [first, TimelineCase.segment(edge, 30, 2, 4, 0)]
        else
          [
            first,
            TimelineCase.segment(10, edge, 2, 4, 0),
            TimelineCase.segment(edge, 30, 2, 4, 0)
          ]
        end

      {%{"models" => [model]}, _} = TimelineCase.run(TimelineCase.inputs(segments, true, 1))
      [level] = model["levels"]
      assert level["final_state"] == :null
      assert level["evaluated_through_s"] == 10
      assert level["status"] == "unknown"
    end
  end
end
