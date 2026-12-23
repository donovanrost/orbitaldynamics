defmodule Orbital.MissionAnalysis.Attitude.Horizon do
  @moduledoc "Explicit finite planning horizon and fixed inertial terminal attitudes."
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Foundation.Arguments
  alias Orbital.Attitude.Motion
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Screening
  alias Orbital.MissionAnalysis.VerificationEvidence
  alias Orbital.MissionAnalysis.Support.Lookahead
  alias Orbital.Foundation.Quaternion
  alias Orbital.MissionAnalysis.Path.Runner

  def new!(nil), do: nil

  def new!(%{start: %Epoch{} = start, stop: %Epoch{} = stop, terminals: terminals} = h)
      when map_size(h) == 3 and is_map(terminals) do
    Arguments.number!(Epoch.to_seconds(start), "horizon start", -1.0e12, 1.0e12)
    Arguments.number!(Epoch.to_seconds(stop), "horizon stop", -1.0e12, 1.0e12)

    unless Orbital.MissionAnalysis.Support.supported_time_scale?(start.scale) and
             start.scale == stop.scale and
             Epoch.to_seconds(stop) > Epoch.to_seconds(start),
           do: raise(ArgumentError, "horizon requires ordered epochs in one explicit scale")

    terminals =
      Map.new(terminals, fn {id, terminal} ->
        Arguments.id!(id)

        value =
          case terminal do
            :unknown ->
              :unknown

            %{
              frame: %Frame{},
              quaternion: q,
              mode: mode,
              angular_velocity_deg_s: w,
              boundary: true
            } = t
            when map_size(t) == 5 ->
              Arguments.id!(mode)

              %{
                t
                | quaternion: Quaternion.new!(q),
                  angular_velocity_deg_s: Arguments.vector!(w, "boundary angular velocity")
              }

            %{frame: %Frame{}, quaternion: q, mode: mode} = t
            when map_size(t) == 3 or
                   (map_size(t) == 4 and is_map_key(t, :pose_derivation) and
                      is_map(t.pose_derivation)) ->
              unless mode == :unknown or is_binary(mode),
                do: raise(ArgumentError, "terminal mode must be declared or :unknown")

              if is_binary(mode), do: Arguments.id!(mode)
              %{t | quaternion: Quaternion.new!(q)}

            _ ->
              raise ArgumentError,
                    "terminal requires an inertial frame, quaternion and payload mode, or :unknown"
          end

        {id, value}
      end)

    %{start: start, stop: stop, terminals: terminals}
  end

  def new!(_), do: raise(ArgumentError, "invalid planning horizon")

  def describe(nil), do: :null

  def describe(h) do
    %{
      "starts_at_s" => Epoch.to_seconds(h.start),
      "ends_at_s" => Epoch.to_seconds(h.stop),
      "time_scale" => Atom.to_string(h.start.scale),
      "terminal_strategy" =>
        if(Enum.any?(h.terminals, fn {_, t} -> is_map(t) and t[:boundary] == true end),
          do: "explicit_activity_boundary_and_fixed_inertial_terminals",
          else: "brake_slew_settle_then_fixed_inertial_hold_at_zero_rate"
        ),
      "terminals" =>
        Map.new(h.terminals, fn {id, t} ->
          {id,
           if(t == :unknown,
             do: %{"status" => "unknown"},
             else:
               %{
                 "quaternion_wxyz" => Tuple.to_list(t.quaternion),
                 "frame" => Atom.to_string(t.frame.name),
                 "frame_center" => Atom.to_string(t.frame.center),
                 "frame_orientation" => Atom.to_string(t.frame.orientation),
                 "mode" => if(t.mode == :unknown, do: :null, else: t.mode)
               }
               |> then(fn row ->
                 if t[:pose_derivation],
                   do: Map.put(row, "pose_derivation", t.pose_derivation),
                   else: row
               end)
               |> then(fn row ->
                 if t[:boundary],
                   do:
                     Map.put(
                       row,
                       "angular_velocity_inertial_deg_s",
                       Tuple.to_list(t.angular_velocity_deg_s)
                     ),
                   else: row
               end)
           )}
        end)
    }
  end

  def validate!(assets, policy) do
    if h = policy.horizon do
      Enum.each(h.terminals, fn {id, t} ->
        unless Map.has_key?(assets, id),
          do: raise(ArgumentError, "terminal names unknown asset #{id}")

        first = hd(assets[id].trajectory.states)

        unless t == :unknown or Frame.compatible?(t.frame, first.frame),
          do: raise(ArgumentError, "terminal frame must match asset inertial frame")
      end)

      Enum.each(assets, fn {_, asset} ->
        unless hd(asset.trajectory.states).epoch.scale == h.start.scale,
          do: raise(ArgumentError, "horizon time scale must match assets")
      end)
    end
  end

  # A known initial state is required exactly at the horizon boundary: there is no
  # implicit propagation of an attitude from an earlier epoch, or uncovered prefix.
  def readiness(asset, policy) do
    h = policy.horizon
    limits = policy.assets[asset.id]
    terminal = h.terminals[asset.id]

    cond do
      limits == nil ->
        :attitude_configuration_missing

      limits.initial == :unknown ->
        :initial_attitude_unknown

      Epoch.to_seconds(limits.initial.epoch) != Epoch.to_seconds(h.start) ->
        :initial_epoch_not_horizon_start

      terminal in [nil, :unknown] ->
        :terminal_attitude_unknown

      terminal.mode == :unknown ->
        :terminal_mode_unknown

      Epoch.to_seconds(hd(asset.trajectory.states).epoch) > Epoch.to_seconds(h.start) or
          Epoch.to_seconds(List.last(asset.trajectory.states).epoch) <
            Epoch.to_seconds(h.stop) ->
        :horizon_outside_trajectory_coverage

      policy.path_constraints == nil ->
        :horizon_path_constraints_missing

      true ->
        nil
    end
  end

  def transition(asset, source, policy) do
    h = policy.horizon
    t = h.terminals[asset.id]

    destination = %{
      "epoch_s" => Epoch.to_seconds(h.stop),
      "quaternion_wxyz" => Tuple.to_list(t.quaternion),
      "angular_velocity_inertial_deg_s" =>
        if(t[:boundary], do: Tuple.to_list(t.angular_velocity_deg_s), else: [0, 0, 0])
    }

    destination =
      if policy.assets[asset.id][:wait_policy],
        do: Map.put(destination, "terminal_mode", t.mode),
        else: destination

    Orbital.Attitude.Motion.SavedMotion.terminal(
      source,
      destination,
      policy.assets[asset.id],
      fn ->
        if t[:boundary],
          do: Motion.continuity(source, destination, policy.assets[asset.id]),
          else: Motion.transition(source, destination, policy.assets[asset.id], :terminal)
      end
    )
  end

  def check(asset, plan, policy, state_at, cache) do
    Runner.transition_in_mode(
      asset,
      plan,
      "terminal_transition_and_hold",
      policy.horizon.terminals[asset.id].mode,
      state_at,
      cache
    )
  end

  def finish(assets, activities, policy, state_at, cache),
    do:
      finish(assets, activities, policy, state_at, cache, fn report, cache ->
        {:ok, report, cache}
      end)

  @doc false
  def finish(_assets, _activities, %{horizon: nil}, _state_at, cache, done),
    do: done.(:null, cache)

  def finish(assets, activities, policy, state_at, cache, done) do
    timelines = Enum.group_by(activities, & &1["asset_id"])
    rows = for {id, asset} <- Enum.sort(assets), do: {id, asset, Map.get(timelines, id, [])}

    rows
    |> checks(policy, state_at, cache)
    |> Enum.reduce_while({%{}, cache}, fn {{id, asset, timeline}, prepared}, {reports, cache} ->
      case finish_asset(id, asset, {timeline, prepared}, policy, state_at, cache) do
        {:ok, report, cache} ->
          row =
            Budget.time_stage("horizon_retention", fn ->
              VerificationEvidence.retain(cache, "horizon_coverage", id, report)
            end)

          {:cont, {Map.put(reports, id, row), cache}}

        error ->
          {:halt, error}
      end
    end)
    |> finish_reports(policy, done)
  end

  defp finish_reports({:error, _} = error, _, _), do: error

  defp finish_reports({reports, cache}, policy, done) do
    statuses = Enum.map(reports, fn {_, r} -> r["status"] end)

    status =
      cond do
        "violated" in statuses -> "violated"
        statuses == [] or "unknown" in statuses -> "unknown"
        true -> "supported"
      end

    {certified, cache} = Map.pop(cache, :certified_idle_horizon, false)

    report =
      %{
        "status" => status,
        "assets" => reports,
        "limits" =>
          cond do
            certified ->
              "Sampled horizon checks include stationary idle intervals certified by enclosure. Mode switches remain declared assumptions."

            Enum.any?(policy.assets, fn {_, a} -> a[:wait_policy] != nil end) ->
              "Sampled full-horizon coverage includes idle assets. Declared wait policies specify terminal mode switch timing."

            true ->
              "Full declared horizon at tested epochs only; includes all idle assets. Terminal modes and instantaneous switches are assumptions, not hardware validation."
          end
      }

    done.(report, cache)
  end

  # Only the enclosure is independent. The ordered fold owns every sampled
  # decision, including shared Sun hits, cache rotation and budget exhaustion.
  defp checks(rows, policy, state_at, cache) do
    with {workers, project} when workers > 1 <- cache[:horizon_lookahead],
         %{} <- proof_source(state_at, cache) do
      jobs =
        for {id, asset, timeline} = row <- rows do
          if timeline == [] and readiness(asset, policy) == nil and
               Map.has_key?(policy.path_constraints.assets, id) and
               not Map.has_key?(policy.horizon.terminals[id], :boundary),
             do: {:horizon, row},
             else: {:inline, row}
        end

      sessions = cache.path.sessions

      Lookahead.stream(
        jobs,
        workers,
        fn :horizon, {_, asset, []} -> project_idle(asset, policy, sessions, project) end,
        stage: :horizon,
        timeout: Map.get(cache, :horizon_timeout, :infinity)
      )
    else
      _ -> Stream.map(rows, &{&1, nil})
    end
  end

  # Construct the plan only as a slot opens. Neither the worker closure nor
  # its result should retain fleet-wide policies, sessions or trajectory tables.
  defp project_idle(%{id: id} = asset, policy, sessions, project) do
    motion = transition(asset, pose(policy.assets[id].initial), policy)

    with {:ok, plan} <- motion, true <- unnamed?(plan) do
      shard = project.(id)
      terminal = policy.horizon.terminals[id]
      path = Map.take(policy.path_constraints.assets[id], [:rules, :modes])

      local = %{
        path: %{
          policy: %{assets: %{id => path}},
          sessions: Map.take(sessions, Enum.map(path.rules, &{id, &1.id}))
        }
      }

      fn ->
        shard.(fn sample, refinement ->
          proof = Screening.idle_horizon(refinement, asset, plan, terminal, sample, local)
          {motion, {:prepared, proof}}
        end)
      end
    else
      _ -> {:inline, {motion, nil}}
    end
  end

  defp proof_source(state_at, %{
         idle_horizon_source: {state_at, %{idle_horizon_bounds: true} = refinement},
         path: %{policy: %{compact_replay: true}}
       }),
       do: refinement

  defp proof_source(_, _), do: nil

  defp unnamed?(plan), do: not Enum.any?(plan["phases"], &Map.has_key?(&1, "mode_name"))

  defp finish_asset(id, asset, {timeline, prepared}, policy, state_at, cache) do
    h = policy.horizon
    last = List.last(timeline)

    base = %{
      "starts_at_s" => Epoch.to_seconds(h.start),
      "ends_at_s" => Epoch.to_seconds(h.stop),
      "scheduled_activity_count" => length(timeline)
    }

    result =
      case readiness(asset, policy) do
        nil ->
          source =
            if last,
              do:
                Orbital.Attitude.Motion.Wait.activity_end(
                  List.last(last["attitude_profile"]),
                  policy,
                  id,
                  last["request_id"]
                ),
              else: pose(policy.assets[id].initial)

          {motion, result} = prepared || {transition(asset, source, policy), nil}

          case motion do
            {:infeasible, evidence} ->
              {:result, "violated", base, evidence, source["epoch_s"], cache}

            {:ok, plan} ->
              case final_check(asset, plan, policy, state_at, cache, last == nil, result) do
                {status, evidence, cache} when status == :ok ->
                  {:result, "supported", Map.put(base, "terminal_motion", plan), evidence,
                   source["epoch_s"], cache}

                {status, _reason, evidence, cache} when status in [:unknown, :infeasible] ->
                  {:result, if(status == :unknown, do: "unknown", else: "violated"),
                   Map.put(base, "terminal_motion", plan), evidence, source["epoch_s"], cache}

                {:error, reason, _cache} ->
                  {:error, reason}
              end
          end

        reason ->
          {:result, "unknown", base, %{"reason" => Atom.to_string(reason)},
           Epoch.to_seconds(h.start), cache}
      end

    case result do
      {:result, status, base, evidence, tail_start, cache} ->
        report =
          Map.merge(base, %{
            "status" => status,
            "terminal_path_evidence" => evidence,
            "uncovered_intervals" =>
              if(status == "supported",
                do: [],
                else: [
                  %{
                    "starts_at_s" => tail_start,
                    "ends_at_s" => Epoch.to_seconds(h.stop),
                    "reason" => "not_fully_supported",
                    "status" => status
                  }
                ]
              )
          })

        # No later finalization stage queries this asset's path rules.
        cache = Runner.release_asset(cache, id)
        # This asset's terminal evidence is closed; project it before retaining the fleet.
        report =
          Map.update!(
            report,
            "terminal_path_evidence",
            &Orbital.MissionAnalysis.ReportData.complete/1
          )

        {:ok, report, cache}

      error ->
        error
    end
  end

  defp final_check(asset, plan, policy, state_at, cache, idle?, prepared) do
    terminal = policy.horizon.terminals[asset.id]

    proof =
      case prepared do
        {:prepared, proof} ->
          proof

        nil ->
          with true <- idle?,
               %{} = refinement <- proof_source(state_at, cache),
               false <- Map.has_key?(terminal, :boundary),
               true <- unnamed?(plan) do
            Screening.idle_horizon(refinement, asset, plan, terminal, state_at, cache)
          else
            _ -> nil
          end
      end

    if proof do
      Runner.certified_terminal(
        asset,
        plan,
        terminal.mode,
        state_at,
        Map.put(cache, :certified_idle_horizon, true),
        proof
      )
    else
      sampled_terminal(asset, plan, policy, state_at, cache)
    end
  end

  defp sampled_terminal(asset, plan, policy, state_at, cache) do
    proofs =
      Orbital.MissionAnalysis.Screening.interval_proofs(
        cache,
        asset,
        plan,
        policy.horizon.terminals[asset.id].mode
      )

    if proofs == [] do
      check(asset, plan, policy, state_at, cache)
    else
      index =
        Enum.reduce(proofs, %{}, fn {_table, field, rows}, acc ->
          Map.merge(acc, Orbital.MissionAnalysis.Path.IntervalIndex.index(rows, field))
        end)

      cache =
        cache
        |> Map.put(:interval_proof_index, index)
        |> Map.put(:proof_fields, Enum.map(proofs, &elem(&1, 1)))

      tables = Map.new(proofs, fn {table, _field, rows} -> {table, rows} end)

      case check(asset, plan, policy, state_at, cache) do
        {:ok, evidence, next} ->
          {:ok, Map.merge(evidence, tables),
           Map.drop(next, [:interval_proof_index, :proof_fields])}

        {status, reason, evidence, next} ->
          {status, reason, Map.merge(evidence, tables),
           Map.drop(next, [:interval_proof_index, :proof_fields])}

        error ->
          error
      end
    end
  end

  defp pose(i),
    do: %{
      "epoch_s" => Epoch.to_seconds(i.epoch),
      "quaternion_wxyz" => Tuple.to_list(i.quaternion),
      "angular_velocity_inertial_deg_s" => Tuple.to_list(i.angular_velocity_deg_s)
    }
end
