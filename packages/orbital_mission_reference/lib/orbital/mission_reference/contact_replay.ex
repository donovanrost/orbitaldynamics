defmodule Orbital.MissionReference.ContactReplay do
  @moduledoc """
  Regenerate Earth-centred RF sample positions and orientations from a reference
  study. Pair this source check with the independent link and allocation audit.
  """
  alias Orbital.MissionReference.{ReferenceResolution, TrajectoryBlocks}
  alias Orbital.MissionAnalysis.Asset.Source
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.Vector3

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
    ids = MapSet.new(rows, & &1["asset_id"])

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
end
