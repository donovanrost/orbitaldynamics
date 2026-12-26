defmodule Orbital.Campaign.CandidateRefresh.ManifestSection do
  @moduledoc """
  The `candidate_refresh` section of a study manifest.

  Registered as a `Orbital.Studies.Manifest.Section` through the
  `:study_manifest_sections` application environment of `:orbital_dynamics`. It
  resolves the accepted planning state, builds one scenario per accepted
  spacecraft state, records the refresh inputs as study metadata and derives the
  ground station and target catalogs from the refresh mission state.
  """

  @behaviour Orbital.Studies.Manifest.Section

  alias Orbital.Campaign.CandidateRefresh.ManifestSection.{
    Catalogs,
    PlanningState,
    RunInputSources
  }

  alias Orbital.{Foundation.Epoch, Astro.Scenario, Foundation.Spacecraft, Foundation.StateVector}
  alias Orbital.Artifact.Encoding
  alias Orbital.Studies.Manifest.{GroundNetworkInput, InputField, TargetCatalogInput}

  @impl true
  def key, do: "candidate_refresh"

  @impl true
  defdelegate ground_stations(source), to: Catalogs

  @impl true
  defdelegate targets(source), to: Catalogs

  @impl true
  def scenarios(%{"candidate_refresh" => %{} = refresh}, central_body) do
    with {:ok, accepted_state} <- accepted_planning_state(refresh),
         {:ok, horizon} <- candidate_refresh_horizon(refresh),
         {:ok, output_step_s} <- required_number(horizon, "output_step_s"),
         {:ok, end_s} <- candidate_refresh_horizon_end(refresh, horizon),
         spacecraft_states = Map.get(accepted_state, "spacecraft_states", []),
         :ok <- validate_spacecraft_states(spacecraft_states) do
      spacecraft_states
      |> Enum.reduce_while({:ok, []}, fn state, {:ok, scenarios} ->
        case candidate_refresh_scenario(state, accepted_state, end_s, output_step_s, central_body) do
          {:ok, scenario} -> {:cont, {:ok, scenarios ++ [scenario]}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
    end
  end

  def scenarios(%{"candidate_refresh" => _refresh}, _central_body),
    do: {:error, {:invalid_field, "candidate_refresh"}}

  def scenarios(_source, _central_body), do: {:ok, []}

  defp candidate_refresh_scenario(
         %{} = state,
         accepted_state,
         end_s,
         output_step_s,
         central_body
       ) do
    with {:ok, scenario_id} <- required(state, "scenario_id"),
         {:ok, spacecraft_id} <- required(state, "spacecraft_id"),
         {:ok, initial_state} <- planning_state_vector(state),
         {:ok, dry_mass_kg} <- spacecraft_dry_mass(state),
         duration_s = end_s - Orbital.Foundation.Epoch.to_seconds(initial_state.epoch),
         :ok <- validate_positive_duration(duration_s, "candidate_refresh.remaining_horizon") do
      spacecraft = Spacecraft.new!(spacecraft_id, dry_mass_kg)

      {:ok,
       Scenario.new!(scenario_id, spacecraft, initial_state,
         duration_s: duration_s,
         output_step_s: output_step_s,
         central_body: central_body,
         metadata: %{
           candidate_refresh: %{
             accepted_snapshot_id: Map.get(accepted_state, "snapshot_id"),
             spacecraft_id: spacecraft_id,
             state_source: Map.get(state, "source", %{}),
             state_quality: Map.get(state, "quality", %{})
           }
         }
       )}
    end
  end

  defp candidate_refresh_scenario(_state, _accepted_state, _end_s, _output_step_s, _central_body),
    do: {:error, {:invalid_field, "candidate_refresh.accepted_planning_state.spacecraft_states"}}

  @impl true
  def metadata(%{"candidate_refresh" => %{} = refresh} = source) do
    with {:ok, accepted_state} <- accepted_planning_state(refresh),
         {:ok, horizon} <- candidate_refresh_horizon(refresh),
         {:ok, current_epoch_s} <- candidate_refresh_current_epoch(refresh, accepted_state),
         {:ok, targets} <- candidate_refresh_target_metadata(refresh),
         {:ok, constraints} <- candidate_refresh_constraints(refresh),
         {:ok, scoring_policy} <- candidate_refresh_scoring_policy(refresh),
         {:ok, objectives} <- candidate_refresh_objectives(refresh),
         {:ok, freshness_policy} <- candidate_refresh_freshness_policy(refresh),
         {:ok, resource_filter_policy} <- candidate_refresh_resource_filter_policy(refresh),
         {:ok, candidate_limit_policy} <- candidate_refresh_candidate_limit_policy(refresh),
         {:ok, approval_policy} <- candidate_refresh_approval_policy(refresh),
         {:ok, operational_feedback} <- candidate_refresh_operational_feedback(refresh),
         {:ok, mission_state} <- candidate_refresh_mission_state(refresh),
         {:ok, source_timeline_feedback_report} <-
           candidate_refresh_timeline_feedback_report(refresh, "source_timeline_feedback_report"),
         {:ok, timeline_feedback_report} <-
           candidate_refresh_timeline_feedback_report(refresh, "timeline_feedback_report"),
         {:ok, source_operational_timeline_report} <-
           candidate_refresh_operational_timeline_report(
             refresh,
             "source_operational_timeline_report"
           ),
         {:ok, operational_timeline_report} <-
           candidate_refresh_operational_timeline_report(refresh, "operational_timeline_report"),
         {:ok, model_assumptions} <- candidate_refresh_model_assumptions(refresh),
         {:ok, resource_summaries} <- candidate_refresh_resource_summaries(refresh),
         {:ok, ground_network} <- candidate_refresh_ground_network(refresh),
         {:ok, prior_candidate_activities} <- candidate_refresh_prior_candidates(refresh) do
      refresh_metadata =
        %{
          "accepted_planning_state" => accepted_state,
          "current_epoch_s" => current_epoch_s,
          "remaining_horizon" => horizon,
          "targets" => targets,
          "constraints" => constraints,
          "scoring_policy" => scoring_policy,
          "objectives" => objectives,
          "freshness_policy" => freshness_policy,
          "resource_filter_policy" => resource_filter_policy,
          "candidate_limit_policy" => candidate_limit_policy,
          "approval_policy" => approval_policy,
          "operational_feedback" => operational_feedback,
          "mission_state" => mission_state,
          "model_assumptions" => model_assumptions,
          "resource_summaries" => resource_summaries,
          "ground_network" => ground_network,
          "prior_candidate_activities" => prior_candidate_activities,
          "run_input_sources" => RunInputSources.build(source)
        }
        |> Encoding.maybe_put("source_timeline_feedback_report", source_timeline_feedback_report)
        |> Encoding.maybe_put("timeline_feedback_report", timeline_feedback_report)
        |> Encoding.maybe_put(
          "source_operational_timeline_report",
          source_operational_timeline_report
        )
        |> Encoding.maybe_put("operational_timeline_report", operational_timeline_report)

      {:ok, refresh_metadata}
    end
  end

  def metadata(%{"candidate_refresh" => _refresh}),
    do: {:error, {:invalid_field, "candidate_refresh"}}

  def metadata(_source), do: {:ok, nil}

  defp accepted_planning_state(refresh), do: PlanningState.resolve(refresh)

  defp candidate_refresh_horizon(%{"remaining_horizon" => %{} = horizon}) do
    with {:ok, output_step_s} <- required_number(horizon, "output_step_s"),
         {:ok, normalized} <- candidate_refresh_horizon_bounds(horizon) do
      {:ok, Map.put(normalized, "output_step_s", output_step_s * 1.0)}
    end
  end

  defp candidate_refresh_horizon(%{"remaining_horizon" => _horizon}),
    do: {:error, {:invalid_field, "candidate_refresh.remaining_horizon"}}

  defp candidate_refresh_horizon(_refresh),
    do: {:error, {:missing_field, "candidate_refresh.remaining_horizon"}}

  defp candidate_refresh_horizon_bounds(%{"starts_at_s" => _start_s, "ends_at_s" => _end_s} = h) do
    with {:ok, start_s} <- required_number(h, "starts_at_s"),
         {:ok, end_s} <- required_number(h, "ends_at_s"),
         :ok <- validate_positive_duration(end_s - start_s, "candidate_refresh.remaining_horizon") do
      {:ok, %{"starts_at_s" => start_s * 1.0, "ends_at_s" => end_s * 1.0}}
    end
  end

  defp candidate_refresh_horizon_bounds(%{"duration_s" => _duration_s} = h) do
    with {:ok, duration_s} <- required_number(h, "duration_s"),
         :ok <- validate_positive_duration(duration_s, "candidate_refresh.remaining_horizon") do
      {:ok, %{"duration_s" => duration_s * 1.0}}
    end
  end

  defp candidate_refresh_horizon_bounds(_horizon),
    do: {:error, {:missing_field, "candidate_refresh.remaining_horizon.ends_at_s"}}

  defp candidate_refresh_horizon_end(_refresh, %{"ends_at_s" => end_s}), do: {:ok, end_s}

  defp candidate_refresh_horizon_end(refresh, %{"duration_s" => duration_s}) do
    with {:ok, accepted_state} <- accepted_planning_state(refresh),
         {:ok, current_epoch_s} <- candidate_refresh_current_epoch(refresh, accepted_state) do
      {:ok, current_epoch_s + duration_s}
    end
  end

  defp candidate_refresh_current_epoch(%{"current_epoch_s" => value}, _accepted_state)
       when is_integer(value) or is_float(value),
       do: {:ok, value * 1.0}

  defp candidate_refresh_current_epoch(%{"current_epoch" => map}, _accepted_state) do
    with {:ok, e} <- Epoch.from_map(map), do: {:ok, Epoch.to_seconds(e)}
  end

  defp candidate_refresh_current_epoch(_refresh, %{"spacecraft_states" => [state | _]}) do
    case Orbital.Campaign.CandidateRefresh.BuildContext.coordinate(get_in(state, ["epoch"])) do
      value when is_integer(value) or is_float(value) -> {:ok, value * 1.0}
      _value -> {:error, {:missing_field, "candidate_refresh.current_epoch_s"}}
    end
  end

  defp candidate_refresh_current_epoch(_refresh, _accepted_state),
    do: {:error, {:missing_field, "candidate_refresh.current_epoch_s"}}

  defp candidate_refresh_target_metadata(%{"targets" => target_specs})
       when is_list(target_specs) do
    {:ok, Enum.map(target_specs, &TargetCatalogInput.metadata/1)}
  end

  defp candidate_refresh_target_metadata(%{"targets" => _targets}),
    do: {:error, {:invalid_field, "candidate_refresh.targets"}}

  defp candidate_refresh_target_metadata(_refresh), do: {:ok, []}

  defp candidate_refresh_constraints(%{"constraints" => %{} = constraints}) do
    with {:ok, min_activity_duration_s} <-
           optional_number(constraints, "min_activity_duration_s"),
         {:ok, avoid_eclipse?} <- optional_boolean(constraints, "avoid_eclipse", true) do
      {:ok,
       %{
         "min_activity_duration_s" => min_activity_duration_s || 0.0,
         "avoid_eclipse" => avoid_eclipse?
       }}
    end
  end

  defp candidate_refresh_constraints(%{"constraints" => _constraints}),
    do: {:error, {:invalid_field, "candidate_refresh.constraints"}}

  defp candidate_refresh_constraints(_refresh),
    do: {:ok, %{"min_activity_duration_s" => 0.0, "avoid_eclipse" => true}}

  defp candidate_refresh_scoring_policy(%{"scoring_policy" => %{} = policy}) do
    with {:ok, target_value_weight} <- optional_number(policy, "target_value_weight"),
         {:ok, contact_value_weight} <- optional_number(policy, "contact_value_weight"),
         {:ok, eclipse_penalty_weight} <- optional_number(policy, "eclipse_penalty_weight"),
         {:ok, downlink_rate_mb_s} <- optional_number(policy, "downlink_rate_mb_s"),
         {:ok, downlink_completion_weight} <-
           optional_number(policy, "downlink_completion_weight"),
         {:ok, observation_objective_weight} <-
           optional_number(policy, "observation_objective_weight"),
         {:ok, collection_latency_observation_weight} <-
           optional_number(policy, "collection_latency_observation_weight") do
      {:ok,
       %{
         "target_value_weight" => target_value_weight || 1.0,
         "contact_value_weight" => contact_value_weight || 0.1,
         "eclipse_penalty_weight" => eclipse_penalty_weight || 1.0,
         "downlink_rate_mb_s" => downlink_rate_mb_s || 1.0,
         "downlink_completion_weight" => downlink_completion_weight,
         "observation_objective_weight" => observation_objective_weight,
         "collection_latency_observation_weight" => collection_latency_observation_weight
       }
       |> Enum.reject(fn {_key, value} -> is_nil(value) end)
       |> Map.new()}
    end
  end

  defp candidate_refresh_scoring_policy(%{"scoring_policy" => _policy}),
    do: {:error, {:invalid_field, "candidate_refresh.scoring_policy"}}

  defp candidate_refresh_scoring_policy(_refresh) do
    {:ok,
     %{
       "target_value_weight" => 1.0,
       "contact_value_weight" => 0.1,
       "eclipse_penalty_weight" => 1.0,
       "downlink_rate_mb_s" => 1.0
     }}
  end

  defp candidate_refresh_objectives(%{"objectives" => objectives}) when is_list(objectives),
    do: {:ok, objectives}

  defp candidate_refresh_objectives(%{"objectives" => _objectives}),
    do: {:error, {:invalid_field, "candidate_refresh.objectives"}}

  defp candidate_refresh_objectives(_refresh), do: {:ok, []}

  defp candidate_refresh_model_assumptions(%{"model_assumptions" => %{} = assumptions}),
    do: {:ok, assumptions}

  defp candidate_refresh_model_assumptions(%{"model_assumptions" => _assumptions}),
    do: {:error, {:invalid_field, "candidate_refresh.model_assumptions"}}

  defp candidate_refresh_model_assumptions(_refresh), do: {:ok, %{}}

  defp candidate_refresh_freshness_policy(refresh),
    do: optional_map(refresh, "freshness_policy")

  defp candidate_refresh_resource_filter_policy(refresh),
    do: optional_map(refresh, "resource_filter_policy")

  defp candidate_refresh_candidate_limit_policy(refresh),
    do: optional_map(refresh, "candidate_limit_policy")

  defp candidate_refresh_approval_policy(refresh),
    do: optional_map(refresh, "approval_policy")

  defp candidate_refresh_operational_feedback(refresh) do
    with {:ok, feedback} <- optional_map(refresh, "operational_feedback") do
      path = "candidate_refresh.operational_feedback.realized_activities"

      case Map.get(feedback, "realized_activities", []) do
        rows when is_list(rows) ->
          Enum.with_index(rows)
          |> Enum.reduce_while({:ok, feedback}, fn {row, i}, acc ->
            case Orbital.Activity.RealizedActivitySpec.issues(row, "#{path}[#{i}]") do
              [] -> {:cont, acc}
              [%{"path" => location} | _] -> {:halt, {:error, {:invalid_field, location}}}
            end
          end)

        _ ->
          {:error, {:invalid_field, path}}
      end
    end
  end

  defp candidate_refresh_mission_state(%{"mission_state" => %{} = mission_state}),
    do: {:ok, mission_state}

  defp candidate_refresh_mission_state(%{"mission_state" => _mission_state}),
    do: {:error, {:invalid_field, "candidate_refresh.mission_state"}}

  defp candidate_refresh_mission_state(_refresh), do: {:ok, %{}}

  defp candidate_refresh_timeline_feedback_report(refresh, key),
    do: optional_map_or_nil(refresh, key)

  defp candidate_refresh_operational_timeline_report(refresh, key) do
    case Map.fetch(refresh, key) do
      {:ok, %{} = report} -> {:ok, report}
      {:ok, reports} when is_list(reports) -> {:ok, reports}
      {:ok, nil} -> {:ok, nil}
      {:ok, _value} -> {:error, {:invalid_field, key}}
      :error -> {:ok, nil}
    end
  end

  defp candidate_refresh_resource_summaries(%{"resource_summaries" => summaries})
       when is_list(summaries),
       do: {:ok, summaries}

  defp candidate_refresh_resource_summaries(%{"resource_summaries" => _summaries}),
    do: {:error, {:invalid_field, "candidate_refresh.resource_summaries"}}

  defp candidate_refresh_resource_summaries(_refresh), do: {:ok, []}

  defp candidate_refresh_ground_network(%{"ground_network" => ground_network})
       when is_list(ground_network),
       do: GroundNetworkInput.parse(ground_network, "candidate_refresh.ground_network")

  defp candidate_refresh_ground_network(%{"ground_network" => _ground_network}),
    do: {:error, {:invalid_field, "candidate_refresh.ground_network"}}

  defp candidate_refresh_ground_network(_refresh), do: {:ok, []}

  defp candidate_refresh_prior_candidates(%{"prior_candidate_activities" => candidates})
       when is_list(candidates),
       do: {:ok, candidates}

  defp candidate_refresh_prior_candidates(%{"prior_candidate_activities" => _candidates}),
    do: {:error, {:invalid_field, "candidate_refresh.prior_candidate_activities"}}

  defp candidate_refresh_prior_candidates(_refresh), do: {:ok, []}

  defp validate_spacecraft_states([_ | _]), do: :ok

  defp validate_spacecraft_states(_states),
    do: {:error, {:missing_field, "candidate_refresh.accepted_planning_state.spacecraft_states"}}

  defp planning_state_vector(%{} = state) do
    with {:ok, state_vector} <- required_map(state, "state_vector"),
         {:ok, position_km} <- required_vector(state_vector, "position_km"),
         {:ok, velocity_km_s} <- required_vector(state_vector, "velocity_km_s"),
         {:ok, epoch} <- planning_state_epoch(state),
         {:ok, frame} <- frame(state) do
      {:ok, StateVector.new!(position_km, velocity_km_s, epoch, frame)}
    end
  end

  defp planning_state_epoch(%{"epoch" => %{} = epoch}) do
    with {:ok, _} <- InputField.scenario_time_scale(epoch), do: Epoch.from_map(epoch)
  end

  defp planning_state_epoch(_state),
    do: {:error, {:missing_field, "candidate_refresh.spacecraft_states.epoch"}}

  defp spacecraft_dry_mass(%{"dry_mass_kg" => value}) when is_integer(value) or is_float(value),
    do: {:ok, value * 1.0}

  defp spacecraft_dry_mass(%{"spacecraft" => %{"dry_mass_kg" => value}})
       when is_integer(value) or is_float(value),
       do: {:ok, value * 1.0}

  defp spacecraft_dry_mass(_state), do: {:ok, 0.0}

  defp validate_positive_duration(duration_s, _field) when duration_s > 0.0, do: :ok
  defp validate_positive_duration(_duration_s, field), do: {:error, {:invalid_field, field}}

  defp required(map, key), do: InputField.required(map, key)
  defp required_map(map, key), do: InputField.required_map(map, key)
  defp required_number(map, key), do: InputField.required_number(map, key)
  defp optional_number(map, key), do: InputField.optional_number(map, key)
  defp optional_boolean(map, key, default), do: InputField.optional_boolean(map, key, default)
  defp optional_map(map, key), do: InputField.optional_map(map, key)
  defp optional_map_or_nil(map, key), do: InputField.optional_map_or_nil(map, key)
  defp required_vector(map, key), do: InputField.required_vector(map, key)
  defp frame(source), do: InputField.frame(source)
end
