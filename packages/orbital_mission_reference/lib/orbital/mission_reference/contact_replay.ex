defmodule Orbital.MissionReference.ContactReplay do
  @moduledoc """
  Regenerate RF sample positions, Earth orientations and joint activity pointing
  from the reference trajectory. Pair this source check with the independent link and allocation audit.
  """
  alias Orbital.MissionReference.{ReferenceResolution, TrajectoryBlocks}
  alias Orbital.MissionAnalysis.Asset.Source
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.{Quaternion, Vector3}

  def verify!(mission, study, report) do
    unless report["baseline_configuration"] === mission and
             report["attitude_study_configuration"] === study,
           do: raise(ArgumentError, "contact replay inputs differ from report")

    ref = study["refinement"]

    options = [
      tracking_lookback_s: ref["tracking_lookback_s"],
      time_tolerance_s: ref["time_tolerance_s"],
      max_extra_evaluations: ref["max_extra_evaluations"]
    ]

    rows = report["contact_allocation"]["sessions"]
    ids = MapSet.new(report["activities"], & &1["asset_id"])

    TrajectoryBlocks.with_store(fn dir ->
      {:ok, p} =
        ReferenceResolution.prepare(
          mission,
          study["resolution_level"],
          options,
          true,
          false,
          false,
          dir,
          anchor_step_s: report["integration_anchor_step_s"],
          prepare_backend: :reference,
          selected_assets: ids
        )

      assets =
        for a <- p.assets, MapSet.member?(ids, a.id), into: %{}, do: {a.id, Source.prepare!(a)}

      state_at = p.options[:window_refinement].state_at

      if study["contact_plan"]["captures"] do
        requests = Map.new(p.requests, &{&1.id, &1})

        for act <- report["activities"], point <- act["attitude_profile"] do
          id = act["asset_id"]
          q = requests[act["request_id"]]
          {:ok, state} = state_at.(assets[id], point["epoch_s"])

          {:ok, scene} = SphericalScene.at(p.context, state, q.subject)

          {key, direction} =
            if q.parameters["direction"] == "transmit" do
              {"transceiver", Vector3.scale(state.position_km, -1)}
            else
              {"imaging", scene.target_direction}
            end

          config = study["attitude"]["assets"][id]["pointing_configurations"][key]
          {:ok, pose} = Orbital.Attitude.Alignment.from_direction(direction, state.frame, config)

          {:ok, env} = SphericalScene.environment_at(p.context, state)

          unless matches?(point["position_km"], state.position_km) and
                   point["to_fixed"] == Enum.map(Tuple.to_list(env.to_fixed), &Tuple.to_list/1) and
                   Quaternion.distance_deg(
                     pose.quaternion,
                     Quaternion.new!(point["quaternion_wxyz"])
                   ) < 1.0e-7,
                 do: raise(ArgumentError, "activity pointing differs from trajectory")
        end
      end

      for row <- rows, sample <- row["samples"] do
        {:ok, state} = state_at.(Map.fetch!(assets, row["asset_id"]), sample["epoch_s"])
        {:ok, env} = SphericalScene.environment_at(p.context, state)
        fixed = Enum.map(Tuple.to_list(env.to_fixed), &Tuple.to_list/1)
        delta = Vector3.subtract(state.position_km, List.to_tuple(sample["position_km"]))

        unless Vector3.norm(delta) <= 1.0e-8 and fixed == sample["to_fixed"],
          do: raise(ArgumentError, "contact sample differs from trajectory or Earth orientation")
      end

      :ok
    end)
  end

  defp matches?([x, y, z], vector), do: Vector3.norm(Vector3.subtract({x, y, z}, vector)) < 1.0e-8
  defp matches?(_, _), do: false
end
