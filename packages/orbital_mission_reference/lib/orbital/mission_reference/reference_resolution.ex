defmodule Orbital.MissionReference.ReferenceResolution do
  @moduledoc "Earth/J2 reference adapter for independent sampling and integration resolution studies."
  alias Orbital.Foundation.{Epoch, CentralBody}
  alias Orbital.MissionAnalysis

  alias Orbital.{
    MissionReference.J2Sampler,
    MissionReference.ReferenceMission,
    MissionAnalysis.WindowRefinement
  }

  def evaluate(config, level, refinement_options) do
    with {:ok, p} <- prepare(config, level, refinement_options) do
      MissionAnalysis.run(p.assets, p.requests, p.context, p.options)
    end
  end

  @doc "Builds sampled inputs and the matching refinement policy for optional planning extensions."
  def prepare(
        config,
        level,
        refinement_options,
        screen? \\ false,
        limb? \\ false,
        site_index? \\ true,
        directory \\ nil,
        controls \\ []
      ) do
    try do
      h = Orbital.Foundation.Arguments.positive!(level["max_step_s"], "max_step_s")

      step =
        Orbital.Foundation.Arguments.positive!(level["sample_step_s"], "sample_step_s")

      anchor_step =
        Orbital.Foundation.Arguments.positive!(
          Keyword.get(controls, :anchor_step_s, h),
          "anchor_step_s"
        )

      logical_count =
        if screen? and is_list(config["assets"]) and is_number(config["duration_s"]),
          do: length(config["assets"]) * (ceil(config["duration_s"] / step) + 1),
          else: 0

      deferred? =
        logical_count > 3_000_000 and not is_nil(directory) and controls[:time_blocks] == true and
          (controls[:admission] != nil or
             Orbital.MissionAnalysis.Screening.valid_grid_budget?(controls[:sparse_grid_budget]))

      if logical_count > 3_000_000 and not deferred? and is_nil(controls[:admission]),
        do:
          raise(
            ArgumentError,
            "refined fleet exceeds 3000000 output states (requires #{logical_count})"
          )

      anchor_config = %{config | "sample_step_s" => anchor_step, "max_step_s" => h}

      p =
        cond do
          directory ->
            ReferenceMission.prepare_anchors!(
              anchor_config,
              directory,
              if(controls[:time_blocks], do: :bounded, else: false),
              Keyword.get(controls, :discovery_workers, 1),
              controls[:admission],
              Keyword.get(controls, :prepare_backend, :native),
              controls[:selected_assets]
            )

          screen? ->
            ReferenceMission.prepare_anchors!(anchor_config)

          true ->
            ReferenceMission.prepare!(anchor_config)
        end

      p =
        if moon = controls[:moon],
          do: %{p | context: Orbital.Astro.SphericalScene.with_moon!(p.context, moon)},
          else: p

      {state_at, screen, limb_lookup, subset} =
        if screen? do
          Orbital.MissionReference.ReferenceResolution.RefinedScreen.projectable!(
            p.assets,
            anchor_step,
            p.context,
            limb?,
            if(site_index?, do: p.requests, else: []),
            Map.get(p, :anchor_tables, %{}),
            controls[:coarse_scan_s],
            case directory do
              {:pipeline, _, _, _} when not deferred? -> :worker_task
              _ -> deferred?
            end,
            if(controls[:certified_interiors], do: refinement_options[:tracking_lookback_s]),
            Keyword.get(controls, :search_backend, :native)
          )
        else
          {sampler, slice} = J2Sampler.projectable!(p.assets, CentralBody.earth(), anchor_step)

          {sampler, nil, nil,
           fn ids ->
             local = slice.(ids)
             fn -> {local, nil} end
           end}
        end

      # Streamed sources use their exact endpoints. Keeping the full
      # sampler in each fetch closure would make a fleet handoff quadratic.
      sample = if is_nil(directory), do: state_at

      project_asset = fn asset ->
        first = hd(asset.trajectory.states)
        start = first.epoch.seconds_since_j2000 * 1.0
        stop = List.last(asset.trajectory.states).epoch.seconds_since_j2000 * 1.0
        count = trunc(:math.floor((stop - start) / step))

        if directory == nil and count > 9998,
          do: raise(ArgumentError, "too many resolution samples")

        states =
          if directory do
            # Streamed trajectories already carry both exact propagated endpoints.
            # Sampling them again would reconstruct two checkpoint blocks per asset.
            Enum.map(asset.trajectory.states, fn state ->
              %{
                state
                | epoch: Epoch.new!(state.epoch.seconds_since_j2000 * 1.0, first.epoch.scale)
              }
            end)
          else
            (Enum.map(0..count, &(start + &1 * step)) ++ [stop])
            |> Enum.uniq()
            |> Enum.sort()
            |> Enum.map(fn t ->
              {:ok, state} = sample.(asset, t)
              %{state | epoch: Epoch.new!(t, first.epoch.scale)}
            end)
          end

        assumptions =
          Map.merge(asset.trajectory.assumptions, %{
            "state_sampling_model" => "local_RK4_from_fixed_J2_anchors",
            "integration_anchor_step_s" => anchor_step,
            "requested_sample_step_s" => step
          })

        trajectory = %{asset.trajectory | states: states, assumptions: assumptions}
        %{asset | trajectory: trajectory}
      end

      assets =
        Enum.map(p.assets, fn
          %Orbital.MissionAnalysis.Asset.Source{} = source ->
            %{source | fetch: fn -> project_asset.(source.fetch.()) end}

          asset ->
            project_asset.(asset)
        end)

      policy = WindowRefinement.new!(Keyword.put(refinement_options, :state_at, state_at))

      scene = p.context

      # Projection runs on the coordinator. Workers receive only their original
      # integration anchors, which can differ from the output sampling mesh.
      shard = fn
        ^state_at, ^screen, ^scene, {:horizon_source, ^limb_lookup} -> true
        _, _, _, {:horizon_source, _} -> false
        ^state_at, ^screen, ^scene, ids -> subset.(ids)
        _, _, _, _ -> raise ArgumentError, "reference discovery sampler or scene changed"
      end

      {:ok,
       %{
         resolved_orbits: Map.take(p.metadata["configuration"], ~w(constellation assets)),
         spool_bytes: Map.get(p, :spool_bytes),
         assets: assets,
         requests: p.requests,
         context: p.context,
         options: [
           max_sample_gap_s: step,
           asset_separation_s: config["asset_separation_s"],
           window_refinement: %{
             policy
             | minimum_sample_count:
                 if(directory, do: ceil(config["duration_s"] / step) + 1, else: 0),
               screening: Orbital.MissionReference.ReferenceResolution.RefinedScreen,
               reference_screen: screen,
               limb_lookup: limb_lookup,
               discovery_shard: shard
           }
         ]
       }}
    rescue
      e in [ArgumentError, KeyError, MatchError] -> {:error, Exception.message(e)}
    end
  end
end
