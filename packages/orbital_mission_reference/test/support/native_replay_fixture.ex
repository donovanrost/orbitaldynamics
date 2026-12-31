defmodule Orbital.MissionReference.NativeReplayFixture do
  @moduledoc false
  import ExUnit.Assertions
  alias Orbital.Astro.Propagators.J2.Batch
  alias Orbital.MissionAnalysis.{Budget, Native}
  alias Orbital.MissionReference.{Attitude.Reference, ImagingStudy}

  def run(platform, batch) do
    :ok = Native.load!(platform)
    :ok = Batch.load(batch)
    imager()
    angular_hold()

    assert catch_error(Orbital.Reflector.Models.Illumination.Native.KernelV9.abi_version()) ==
             :nif_not_loaded

    :ok
  end

  # Build the scene on the executing node. No native state crosses the peer boundary.
  def illumination(slope) do
    alias Orbital.MissionReference.ReferenceMission
    alias Orbital.Reflector.Models.Illumination

    mission =
      ReferenceMission.load!("priv/studies/reference_illumination.json")
      |> ReferenceMission.prepare!()

    [asset] = mission.assets
    [request] = mission.requests

    {:ok, session, _} =
      Illumination.prepare(request, asset.capabilities[Illumination], mission.context)

    assert session.backend == {:native, 9}
    session = %{session | bias_slope: slope, target_radius: 3.0}
    states = Enum.take(asset.trajectory.states, 32)
    work = [{0, 0, nil} | for(i <- 1..(length(states) - 1), do: {i, 0, i - 1})]

    Illumination.evaluate_indexed(
      Illumination.batch_descriptor(session),
      states,
      [session],
      work,
      [0, 1]
    )
  end

  def power({module, generation}, native) do
    {mission, study} = module.inputs!(1, 12)

    study = configure_power(study, generation)

    options = module.options(mission)

    if native do
      {report, stages} =
        Budget.with_stage_times(fn ->
          Reference.run!(mission, study, Keyword.put(options, :path_kernel, :native))
        end)

      if generation == :thermal do
        assert Map.get(stages, "thermal_native", 0) > 0
      else
        assert Map.get(stages, "battery_native_hold", 0) > 0
        if generation, do: assert(Map.get(stages, "shadow_native_intervals", 0) > 0)
      end

      report
    else
      Reference.run!(mission, study, options)
    end
  end

  defp configure_power(study, nil), do: study

  defp configure_power(study, :thermal) do
    alias Orbital.MissionAnalysis.Resource.Model
    [battery | rest] = study["resources"]["assets"]["demo-1"]

    nodes =
      for id <- ~w(pack bus) do
        %{
          "id" => id,
          "initial_temperature_k" => 280,
          "heat_capacity_j_k" => 100,
          "survival" => [150, 500],
          "operating" => [200, 450]
        }
      end

    network = %{
      "id" => "thermal",
      "model" => "thermal_network",
      "configuration" => %{
        "battery_resource_id" => battery["id"],
        "nodes" => nodes,
        "couplings" => [],
        "surfaces" => [],
        "heaters" => [
          %{
            "id" => "strip",
            "node" => "pack",
            "on_k" => 280,
            "off_k" => 281,
            "initially_on" => false,
            "power_w" => 2
          }
        ],
        "absolute_tolerance_k" => 0.00001,
        "max_substeps_per_interval" => 256,
        "phase_heat_w" => Map.new(Model.phases(), &{&1, %{}})
      }
    }

    study
    |> put_in(["resources", "assets", "demo-1"], [battery, network | rest])
    |> update_in(["path_constraints", "assets", "demo-1", "modes"], fn modes ->
      Map.new(modes, fn {id, parameters} ->
        {id,
         Map.merge(parameters, %{
           "network_heat_w" => %{},
           "network_rejection_w_k" => %{},
           "network_operating" => []
         })}
      end)
    end)
  end

  defp configure_power(study, generation) do
    update_in(study, ["resources", "assets", "demo-1"], fn [battery | rest] ->
      [put_in(battery, ["configuration", "generation"], generation) | rest]
    end)
  end

  defp imager do
    {mission, study} = ImagingStudy.inputs!(1, 12)

    options =
      Keyword.merge(ImagingStudy.options(mission), prepare_backend: :native, path_kernel: :native)

    {report, times} = Budget.with_stage_times(fn -> Reference.run!(mission, study, options) end)
    assert report["contact_allocation"]["sessions"] != []
    assert report["activities"] != []
    assert Map.get(times, "solar_contact_native", 0) > 0, inspect(times)
    # The recorder needs scalar callbacks. Exercise the battery-only fast
    # path on the same imager trajectory and pointing phases.
    images = Enum.filter(mission["requests"], &(&1["model"] == "imaging"))
    mission = %{mission | "requests" => images}

    power =
      study
      |> Map.delete("contact_plan")
      |> put_in(
        ["path_constraints", "assets", "demo-1", "activity_modes"],
        Map.new(images, &{&1["id"], "collect"})
      )
      |> update_in(["resources", "assets", "demo-1"], fn [battery, _] -> [battery] end)

    sites =
      Map.new(
        images,
        &{&1["target"]["id"], %{"priority" => &1["value"], "demand_s" => &1["duration_s"]}}
      )

    options =
      Keyword.merge(options,
        shared_demand: %{sites: sites, site_change_s: 2, workers: 4},
        idle_battery_bounds: true
      )

    {power_report, times} =
      Budget.with_stage_times(fn ->
        Reference.run!(mission, power, options)
      end)

    assert power_report["evidence_replay"]["native_prepared_assets"] == 1
    assert Map.get(times, "battery_native_hold", 0) > 0, inspect(times)
  end

  defp angular_hold do
    alias Orbital.Astro.{Propagators.J2, SphericalScene}
    alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
    alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector}
    alias Orbital.MissionAnalysis.Path.Checks.Angular
    alias Orbital.MissionReference.ReferenceResolution.{Hold, RefinedScreen}

    {:ok, data} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

    scene =
      SphericalScene.new!(
        CentralBody.earth(),
        Frame.earth_inertial_j2000(),
        :utc,
        {CachedEnvironment, data}
      )

    t = 820_500_000.0

    first =
      StateVector.new!({7000.0, 0.0, 0.0}, {0.0, 7.4, 0.0}, Epoch.new!(t, :utc), scene.frame)

    {:ok, last} = J2.coast(first, scene.body, 30, 30)
    asset = %{id: "sat", trajectory: %{states: [first, last]}, capabilities: %{}}
    {sample, _, lookup} = RefinedScreen.build!([asset], 30, scene, true)
    refinement = %{state_at: sample, path_state: lookup}
    limb = %{kind: "body_limb", scene: scene, axis: {0, 1, 0}, low: -180, high: 180}

    cache = %{
      path: %{
        policy: %{assets: %{"sat" => %{rules: [%{id: "limb"}]}}},
        sessions: %{{"sat", "limb"} => %{module: Angular, session: limb}}
      },
      path_stage: "hold",
      phase_checks: %{entries: %{}, state_at: sample},
      path_section: %{
        "starts_after_s" => 0,
        "ends_after_s" => 30,
        "quaternion_wxyz" => [1, 0, 0, 0],
        "angular_acceleration_inertial_deg_s2" => [0, 0, 0],
        "angular_velocity_inertial_deg_s" => [0, 0, 0]
      }
    }

    assert {:ok, %{verdict: 0} = hold, ["limb"]} =
             Hold.prepare(refinement, asset, %{}, cache, t, t + 30)

    assert :supported = Hold.check(hold, :native, t, 0.25, 120, {0, 0})
  end
end
