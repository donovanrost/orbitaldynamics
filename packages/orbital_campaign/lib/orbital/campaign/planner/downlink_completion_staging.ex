defmodule Orbital.Campaign.Planner.DownlinkCompletionStaging do
  @moduledoc false

  alias Orbital.CampaignEvidence.ScalarValues

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    CampaignEvidence.ActivityIdentity,
    CampaignEvidence.ActivityTiming,
    CampaignEvidence.DownlinkActivityNormalization,
    Campaign.Planner.DownlinkCompletionAddition,
    CampaignEvidence.DownlinkCompletionCandidates,
    CampaignEvidence.DownlinkObjectiveRequirements,
    CampaignEvidence.ProviderResultValues,
    Campaign.Planner.RepairCandidateDiff,
    CampaignEvidence.ObjectivePressure.ScoreTermIdentifiers
  }

  def stage(
        candidate_plan,
        warnings,
        event,
        request,
        source_candidate_activities,
        candidate_diff_by_replacement_id
      ) do
    required_downlink_mb = required_downlink_mb(event, request)

    current_downlink_mb =
      case Map.get(event, "planned_downlink_mb") do
        value when is_number(value) -> value
        _value -> planned_downlink_mb(candidate_plan["activities"], event)
      end

    required_contacts =
      event
      |> Map.get(
        "required_contacts",
        required_downlink_contacts(request)
      )
      |> ceil_count()

    current_contacts =
      case Map.get(event, "planned_contacts") do
        value when is_number(value) -> ceil_count(value)
        _value -> current_contacts(candidate_plan["activities"], event)
      end

    needed_contacts = max(required_contacts - current_contacts, 0)

    needed_downlink_mb =
      case required_downlink_mb do
        value when is_number(value) -> max(value - current_downlink_mb, 0.0)
        _value -> 0.0
      end

    if needed_contacts == 0 and needed_downlink_mb <= 0.0 do
      {candidate_plan, warnings}
    else
      source_candidate_activities
      |> select(
        event,
        request,
        candidate_plan,
        needed_contacts,
        needed_downlink_mb
      )
      |> apply_selection(
        candidate_plan,
        warnings,
        event,
        candidate_diff_by_replacement_id,
        %{
          "required_downlink_mb" => required_downlink_mb,
          "planned_downlink_mb" => current_downlink_mb
        }
      )
    end
  end

  defp current_contacts(activities, event) do
    activities
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.count(
      &(downlink_activity?(&1) and
          downlink_completion_event_match?(&1, event))
    )
  end

  defp ceil_count(value) when is_integer(value), do: max(value, 0)
  defp ceil_count(value) when is_float(value), do: value |> Float.ceil() |> trunc() |> max(0)
  defp ceil_count(_value), do: 0

  defp select(
         source_candidate_activities,
         event,
         request,
         candidate_plan,
         needed_contacts,
         needed_downlink_mb
       ) do
    source_candidate_activities
    |> DownlinkCompletionCandidates.candidates(
      event,
      request
    )
    |> select_candidates(
      occupied_activities(candidate_plan["activities"], event),
      needed_contacts,
      needed_downlink_mb
    )
  end

  defp apply_selection(
         [],
         candidate_plan,
         warnings,
         _event,
         _candidate_diffs,
         _context
       ) do
    {candidate_plan,
     ["downlink completion gap not staged: no_validated_candidate_window" | warnings]}
  end

  defp apply_selection(
         downlinks,
         candidate_plan,
         warnings,
         event,
         candidate_diff_by_replacement_id,
         throughput_context
       ) do
    staged_downlink_mb = planned_downlink_mb(downlinks, event)
    throughput_context = Map.put(throughput_context, "staged_downlink_mb", staged_downlink_mb)

    additions =
      Enum.map(
        downlinks,
        &addition(&1, event, candidate_diff_by_replacement_id, throughput_context)
      )

    candidate_plan =
      candidate_plan
      |> Map.update!("activities", &(additions ++ &1))
      |> Map.update!("strategic_additions", &(additions ++ &1))

    {candidate_plan, warnings}
  end

  defp occupied_activities(activities, event) do
    ignored_ids = provider_failed_downlink_activity_ids(event)

    if MapSet.size(ignored_ids) == 0 do
      activities
    else
      Enum.reject(activities, &MapSet.member?(ignored_ids, activity_id(&1)))
    end
  end

  defp provider_failed_downlink_activity_ids(%{"contact_result" => result} = event) do
    if provider_result_failure_value?(result) do
      [
        event["missed_downlink_activity_id"],
        event["missed_downlink_activity_ids"],
        event["source_activity_id"],
        event["source_activity_ids"],
        event["missed_downlink"],
        event["missed_downlinks"],
        event["source_contact"],
        event["source_contacts"]
      ]
      |> Enum.flat_map(&split_activity_ids(&1))
      |> MapSet.new()
    else
      MapSet.new()
    end
  end

  defp provider_failed_downlink_activity_ids(_event), do: MapSet.new()

  defp split_activity_ids(value) when is_binary(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp split_activity_ids(values) when is_list(values) do
    Enum.flat_map(values, &split_activity_ids(&1))
  end

  defp split_activity_ids(%{} = value) do
    value
    |> ScoreTermIdentifiers.activity_id_values()
    |> Enum.flat_map(&split_activity_ids(&1))
  end

  defp split_activity_ids(_value), do: []

  defp select_candidates(candidates, occupied_activities, needed_count, needed_mb) do
    candidates
    |> Enum.reduce_while({[], occupied_activities, 0.0}, fn candidate, {selected, occupied, mb} ->
      cond do
        requirement_met?(selected, mb, needed_count, needed_mb) ->
          {:halt, {selected, occupied, mb}}

        Enum.any?(occupied, &ActivityTiming.overlaps?(&1, candidate)) ->
          {:cont, {selected, occupied, mb}}

        true ->
          {:cont,
           {
             [candidate | selected],
             [candidate | occupied],
             mb + downlink_activity_mb(candidate)
           }}
      end
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  defp requirement_met?(selected, mb, needed_count, needed_mb) do
    count_met? = needed_count <= 0 or length(selected) >= needed_count
    mb_met? = needed_mb <= 0.0 or mb >= needed_mb

    count_met? and mb_met?
  end

  defp addition(candidate, event, candidate_diff_by_replacement_id, throughput_context) do
    candidate_diff =
      candidate_diff_by_replacement_id
      |> Map.get(activity_id(candidate))
      |> candidate_diff_match("replacement")

    DownlinkCompletionAddition.build(
      candidate,
      event,
      candidate_diff,
      throughput_context,
      downlink_activity_mb(candidate)
    )
  end

  defp candidate_diff_match(nil, _scope), do: nil
  defp candidate_diff_match([], _scope), do: nil
  defp candidate_diff_match(%{} = row, _scope), do: row
  defp candidate_diff_match([row], _scope), do: row

  defp candidate_diff_match(rows, scope) when is_list(rows) do
    RepairCandidateDiff.match(rows, scope)
  end

  defp activity_id(activity),
    do: ActivityIdentity.activity_id(activity)

  defp provider_result_failure_value?(result),
    do: ProviderResultValues.success_value(result) == :failure

  defp downlink_activity_mb(activity) do
    activity_capacity =
      ScalarValues.numeric_or_nil(Map.get(activity, "capacity_adjusted_throughput_mb"))

    model_capacity =
      ScalarValues.numeric_or_nil(
        get_in(activity, ["throughput_model", "capacity_adjusted_throughput_mb"])
      )

    cond do
      is_number(activity_capacity) ->
        activity_capacity * 1.0

      is_number(model_capacity) ->
        model_capacity * 1.0

      true ->
        throughput_mb =
          ScalarValues.numeric_or_nil(Map.get(activity, "estimated_throughput_mb")) ||
            ScalarValues.numeric_or_nil(Map.get(activity, "planned_throughput_mb")) || 0.0

        station_capacity_fraction =
          ScalarValues.numeric_or_nil(
            get_in(activity, ["throughput_model", "station_capacity_fraction"])
          ) ||
            ScalarValues.numeric_or_nil(Map.get(activity, "station_capacity_fraction")) || 1.0

        throughput_mb * station_capacity_fraction
    end
  end

  defp downlink_activity?(activity), do: DownlinkActivityNormalization.downlink?(activity)

  defp downlink_completion_event_match?(candidate, event) do
    DownlinkCompletionCandidates.event_match?(
      candidate,
      event
    )
  end

  defp required_downlink_contacts(request) do
    DownlinkObjectiveRequirements.required_contacts(
      request.mission_state,
      request.prior_plan
    )
  end

  defp required_downlink_mb(%{} = event, request) do
    objective_required_downlink_mb(event) || mission_required_downlink_mb(request.mission_state)
  end

  defp objective_required_downlink_mb(%{} = objective) do
    DownlinkObjectiveRequirements.required_mb(objective)
  end

  defp objective_required_downlink_mb(_objective), do: nil

  defp mission_required_downlink_mb(mission_state) do
    mission_state
    |> downlink_completion_objectives()
    |> Enum.map(&objective_required_downlink_mb/1)
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> nil
      values -> Enum.sum(values)
    end
  end

  defp downlink_completion_objectives(mission_state) do
    DownlinkObjectiveRequirements.objectives(mission_state)
  end

  defp planned_downlink_mb(activities, objective) do
    DownlinkObjectiveRequirements.planned_mb(
      activities,
      objective
    )
  end
end
