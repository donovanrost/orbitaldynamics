defmodule Orbital.MissionReference.ImagingStudyTest do
  # Avoid overlapping the two fleet resource replays on the same schedulers.
  use ExUnit.Case, async: true, group: :fleet_day_replay
  alias Orbital.MissionReference.{Attitude.Reference, ImagingStudy}
  alias Orbital.Attitude.Motion.Wait
  alias Orbital.MissionAnalysis.Models.Registry
  alias Orbital.MissionAnalysis.Scheduling.SharedDemand
  alias Orbital.Imager.Models.Imaging
  alias Orbital.Reflector.Models.Illumination

  defmodule Other do
    def id, do: "other.imaging"
  end

  test "registry names are unique, explicit and confined to known modules" do
    registry = Registry.models()
    assert Registry.resolve!(registry, "imaging") == Imaging
    assert Registry.resolve!(registry, Illumination.id()) == Illumination

    assert Registry.resolve!(Registry.checks(), "reflected_beam") ==
             Orbital.Reflector.Path.Checks.ReflectedBeam

    assert_raise ArgumentError, fn -> Registry.index([Imaging, Imaging]) end
    assert_raise ArgumentError, fn -> Registry.index([Imaging, Other]) end
    name = "unknown_plugin_#{System.unique_integer([:positive])}"
    assert_raise ArgumentError, fn -> Registry.resolve!(registry, name) end
    assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
  end

  test "site identity separates co-located services and caps repeated credit across spacecraft" do
    sites = Map.new(["photo", "light"], &{&1, %{"priority" => 1, "demand_s" => 10}})
    photo = %{id: "a", model: Imaging, subject: %{id: "photo", latitude_deg: 0, longitude_deg: 0}}
    light = %{photo | id: "b", model: Illumination}
    assert_raise ArgumentError, fn -> SharedDemand.request_map!([photo, light], sites) end
    light = put_in(light.subject.id, "light")
    assert map_size(SharedDemand.request_map!([photo, light], sites)) == 2

    rows =
      for {id, asset, site, t} <- [
            {"one", "sat", "photo", 0},
            {"two", "sat", "light", 5},
            {"three", "sat", "light", 11},
            {"four", "other", "photo", 0}
          ] do
        %{"id" => id, "asset" => asset, "site" => site, "start_s" => t, "end_s" => t + 10}
      end

    assert length(SharedDemand.plan!(Enum.take(rows, 3), sites, 2)["selected"]) == 1
    assert length(SharedDemand.plan!(Enum.take(rows, 3), sites, 1)["selected"]) == 2
    assert SharedDemand.plan!(rows, sites, 2)["credited_s"] == %{"photo" => 10, "light" => 10}
  end

  test "braking retains an unmodified source mode for a passive payload" do
    policy = %{
      assets: %{"sat" => %{wait_policy: %{}}},
      path_constraints: %{assets: %{"sat" => %{activity_modes: %{"light" => "reflecting"}}}}
    }

    assert Wait.activity_end(%{}, policy, "sat", "light") == %{"source_mode" => "reflecting"}
  end

  test "direct fleet replay generates exactly one frame per booking and accepts the same collect on a 1 s path mesh" do
    # The first half-day has two distinct collects and RF playback. Keep the
    # real discovery and resource meshes, but skip unrelated later passes.
    {mission, study} = ImagingStudy.inputs!(1, 6)
    {m, s} = through(mission, study, mission["epoch_s"] + 12 * 3600)
    r = Reference.run!(m, s, ImagingStudy.options(m))
    PortableArtifact.assert_portable({m, s, r})
    resources = r["attitude_planning"]["resource_feasibility"]
    assert resources["status"] == "supported"
    recorder = Enum.find(resources["assets"]["demo-1"]["models"], &(&1["id"] == "recorder"))
    state = List.last(recorder["levels"])["final_state"]
    captures = Enum.filter(r["activities"], &(&1["type"] == "image"))
    assert length(captures) >= 2
    assert_in_delta state["generated_bit"], 125_829_120 * length(captures), 0.1
    assert state["delivered_bit"] > 0
    assert_in_delta state["stored_bit"] + state["delivered_bit"], state["generated_bit"], 0.1
    %{"request_id" => id, "starts_at_s" => start} = hd(captures)
    one = %{m | "requests" => Enum.filter(m["requests"], &(&1["id"] == id))}

    study =
      s
      |> Map.delete("contact_plan")
      |> put_in(["path_constraints", "assets", "demo-1", "activity_modes"], %{id => "collect"})

    # Only the first booking and its return to standby matter to these probes.
    {one, study} = through(one, study, ceil(start) + 600)

    outcomes =
      for step <- [5, 1] do
        result =
          Reference.run!(
            one,
            put_in(study, ["path_constraints", "sample_steps_s"], [step]),
            ImagingStudy.options(one)
          )

        assert [activity] = result["activities"]
        {activity["starts_at_s"], result["attitude_planning"]["path_status"]}
      end

    assert [{_, "supported"}] = Enum.uniq(outcomes)

    slow =
      update_in(study, ["resources", "assets", "demo-1"], fn [battery, storage] ->
        [battery, put_in(storage, ["configuration", "max_write_bit_s"], 1000)]
      end)

    rejected = Reference.run!(one, slow, ImagingStudy.options(one))
    assert rejected["activities"] == []
    assert contains?(rejected["selection_decisions"], "data_storage_write_rate")

    # Start full. Without a pass there is no space for the first image.
    # The same allocation before the collection makes that booking possible.
    storage_path = ["resources", "assets", "demo-1", Access.at(1), "configuration"]

    full =
      update_in(study, storage_path, fn config ->
        Map.merge(config, %{"initial_bit" => config["capacity_bit"], "downlink_contacts" => []})
      end)

    refused = Reference.run!(one, full, ImagingStudy.options(one))
    assert refused["activities"] == []
    assert contains?(refused["selection_decisions"], "data_storage_capacity")

    early = %{
      "contact_id" => "early",
      "starts_at_s" => m["epoch_s"],
      "ends_at_s" => m["epoch_s"] + 300,
      "rate_bit_s" => 10_000_000,
      "efficiency" => 0.8,
      "source" => "External allocation"
    }

    released = put_in(full, storage_path ++ ["downlink_contacts"], [early])

    assert [%{"request_id" => ^id}] =
             Reference.run!(one, released, ImagingStudy.options(one))["activities"]
  end

  defp through(mission, study, stop) do
    requests = Enum.map(mission["requests"], &%{&1 | "ends_at_s" => stop})
    mission = %{mission | "duration_s" => stop - mission["epoch_s"], "requests" => requests}
    study = put_in(study, ["horizon", "ends_at_s"], stop)

    if Map.has_key?(study, "contact_plan") do
      {mission, put_in(study, ["contact_plan", "demands", "demo-1", "ends_at_s"], stop)}
    else
      {mission, study}
    end
  end

  defp contains?(map, value) when is_map(map), do: contains?(Map.values(map), value)
  defp contains?(list, value) when is_list(list), do: Enum.any?(list, &contains?(&1, value))

  defp contains?(item, value) do
    item == value
  end
end
