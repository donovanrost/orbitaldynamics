defmodule OrbitalWorkbench.EventsTest do
  use ExUnit.Case, async: true
  alias OrbitalWorkbench.{Events, Workbench}
  alias OrbitalDynamics.MissionAnalysis.ReferenceMission

  defmodule Broken do
    @behaviour OrbitalWorkbench.Events.Adapter
    def type,
      do: %{"id" => "broken", "label" => "Broken", "shape" => "instant", "subject" => "mission"}

    def applies?(_), do: true
    def events(_), do: raise("detector exploded")
  end

  defp illumination(ltan) do
    mission =
      Workbench.template("reference_illumination")
      |> Map.update!("assets", fn [a] -> [Map.put(a, "local_time_ascending_node_h", ltan)] end)

    %{"mission" => mission}
  end

  defp compute(inputs, adapters \\ Events.adapters()),
    do: Events.compute(ReferenceMission.prepare!(inputs["mission"]), inputs, adapters)

  test "a mid-morning orbit has one eclipse per orbit; a dawn-dusk orbit stays sunlit" do
    inputs = illumination(10.5)
    epoch = inputs["mission"]["epoch_s"]
    %{"types" => types, "events" => events} = compute(inputs)

    assert [%{"start" => start, "end" => stop, "asset" => "demo-1"}] =
             Enum.filter(events, &(&1["type"] == "eclipse"))

    assert_in_delta start - epoch, 1416, 5
    assert_in_delta stop - start, 2092, 5

    eclipse = Enum.find(types, &(&1["id"] == "eclipse"))

    assert %{
             "display" => "condition",
             "shape" => "interval",
             "subject" => "asset",
             "source" => "computed",
             "status" => "complete",
             "count" => 1
           } = eclipse

    assert "cylindrical_shadow" in eclipse["limits"]

    %{"events" => dawn_dusk} = compute(illumination(18))
    refute Enum.any?(dawn_dusk, &(&1["type"] == "eclipse"))
  end

  test "equator crossings carry direction and mark the orbit counter; the start boundary is dropped" do
    %{"types" => types, "events" => events} = compute(illumination(18))
    crossings = Enum.filter(events, &(&1["type"] == "equator_crossing"))
    assert Enum.map(crossings, & &1["direction"]) == ["southbound", "northbound"]
    assert Enum.all?(crossings, &(&1["end"] == nil))

    assert %{"shape" => "instant", "roles" => %{"orbit_counter" => "northbound"}} =
             Enum.find(types, &(&1["id"] == "equator_crossing"))

    refute Enum.any?(types, &(&1["id"] == "command_contact"))
  end

  test "declared command contacts keep their station and the requests that depend on them" do
    inputs = %{
      "mission" => Workbench.template("reflect_like_assessment_reference"),
      "planning" => Workbench.template("reflect_like_assessment_planning")
    }

    %{"types" => types, "events" => events} =
      compute(inputs, [OrbitalWorkbench.Events.CommandContacts])

    assert [
             %{
               "id" => "command_contact",
               "source" => "declared",
               "subject" => "asset_station",
               "count" => 6
             }
           ] = types

    early = Enum.find(events, &(&1["attrs"]["id"] == "early-cmd-1"))

    assert %{
             "asset" => "demo-1",
             "station" => "synthetic_shared_station",
             "attrs" => %{"requests" => ["early-1"]}
           } = early

    assert early["end"] > early["start"]
  end

  test "a failing adapter is recorded in the catalog and does not stop the others" do
    log =
      ExUnit.CaptureLog.capture_log(fn ->
        send(
          self(),
          compute(illumination(18), [Broken, OrbitalWorkbench.Events.EquatorCrossings])
        )
      end)

    assert log =~ "detector exploded"
    assert_received %{"types" => types}

    assert [
             %{"id" => "broken", "status" => "failed", "count" => 0},
             %{"id" => "equator_crossing", "status" => "complete"}
           ] = types
  end

  test "every planner opportunity lies inside its target's darkness and the spacecraft's visibility" do
    inputs = illumination(18)
    prepared = ReferenceMission.prepare!(inputs["mission"])

    {:ok, report} =
      OrbitalDynamics.MissionAnalysis.run(
        prepared.assets,
        prepared.requests,
        prepared.context,
        prepared.options
      )

    %{"types" => types, "events" => events} = Events.compute(prepared, inputs)
    assert Enum.all?(types, &(&1["status"] == "complete"))
    [request] = inputs["mission"]["requests"]
    target = request["target"]["id"]
    dark = Enum.filter(events, &(&1["type"] == "target_darkness" and &1["target"] == target))
    seen = Enum.filter(events, &(&1["type"] == "target_visibility" and &1["target"] == target))
    assert dark != [] and seen != []
    assert hd(dark)["attrs"]["max_sun_elevation_deg"] == -6

    # The run starts at local dusk and ends in darkness, so the last dark window is cut by the run's end.
    assert List.last(dark)["attrs"]["clipped"]
    assert hd(seen)["attrs"]["requests"] == [request["id"]]

    opportunities = report["opportunities"]
    assert opportunities != []

    inside? = fn windows, o ->
      Enum.any?(
        windows,
        &(&1["start"] <= o["starts_at_s"] + 1 and &1["end"] >= o["ends_at_s"] - 1)
      )
    end

    for o <- opportunities do
      assert inside?.(dark, o), "opportunity #{inspect(o["id"])} outside target darkness"

      assert inside?.(Enum.filter(seen, &(&1["asset"] == o["asset_id"])), o),
             "opportunity outside visibility"
    end
  end

  test "a study can choose which event types to compute" do
    inputs = Map.put(illumination(18), "events", ["equator_crossing"])
    %{"types" => types} = compute(inputs)
    assert Enum.map(types, & &1["id"]) == ["equator_crossing"]
  end
end
