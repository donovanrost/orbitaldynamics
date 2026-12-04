defmodule OrbitalDynamics.CampaignPlanner.RepairSourceReports do
  @moduledoc false

  # The source reports a repair reads from its candidate refresh (a map, or
  # nil for none; anything else raises FunctionClauseError), key-stringified:
  #
  #   * `field/3`: one field of a given shape;
  #   * `first/2`: the first map among a report's source then canonical key
  #     values (lists flattened one level);
  #   * `all/2`: every such map;
  #   * `direct/2`: one key's map, read from the candidate refresh as given.

  alias OrbitalDynamics.CampaignPlanner.{
    CandidateRejectionPressureEvents,
    CandidateReviewSourceReports,
    ValueEncoding
  }

  ## Candidate refresh fields

  def refreshed_windows(candidate_refresh),
    do: field(candidate_refresh, "refreshed_windows", :map)

  def candidate_refresh_assumptions(candidate_refresh),
    do: field(candidate_refresh, "assumptions", :map)

  def candidate_refresh_model_limits(candidate_refresh),
    do: field(candidate_refresh, "model_limits", :list)

  def candidate_refresh_accepted_planning_state(candidate_refresh),
    do: field(candidate_refresh, "accepted_planning_state", :map)

  def candidate_refresh_remaining_horizon(candidate_refresh),
    do: field(candidate_refresh, "remaining_horizon", :map)

  def candidate_refresh_operational_feedback(candidate_refresh),
    do: field(candidate_refresh, "operational_feedback", :map)

  def candidate_refresh_warnings(candidate_refresh),
    do: field(candidate_refresh, "warnings", :list)

  def candidate_refresh_provenance(candidate_refresh),
    do: field(candidate_refresh, "provenance", :non_empty_map)

  def source_window_lineage(candidate_refresh),
    do: field(candidate_refresh, "source_window_lineage", :maps)

  def validation_records(candidate_refresh),
    do: field(candidate_refresh, "validation_records", :maps)

  ## Reports

  def contact_intent_summary(candidate_refresh),
    do: first(candidate_refresh, "contact_intent_summary")

  def realized_state_snapshot(candidate_refresh),
    do: first(candidate_refresh, "realized_state_snapshot")

  def contact_filter(candidate_refresh), do: direct(candidate_refresh, "contact_filter_report")

  def contact_allocation(candidate_refresh),
    do: direct(candidate_refresh, "contact_allocation_report")

  def contact_allocation_summary(candidate_refresh),
    do: first_of_all(candidate_refresh, "contact_allocation_summary")

  def contact_allocation_summaries(candidate_refresh),
    do: all(candidate_refresh, "contact_allocation_summary")

  def contact_allocation_station_pressure_summary(candidate_refresh),
    do: first_of_all(candidate_refresh, "contact_allocation_station_pressure_summary")

  def contact_allocation_station_pressure_summaries(candidate_refresh),
    do: all(candidate_refresh, "contact_allocation_station_pressure_summary")

  def contact_allocation_reservation_conflict_summary(candidate_refresh),
    do: first_of_all(candidate_refresh, "contact_allocation_reservation_conflict_summary")

  def contact_allocation_reservation_conflict_summaries(candidate_refresh),
    do: all(candidate_refresh, "contact_allocation_reservation_conflict_summary")

  def contact_allocation_capacity_pack_summary(candidate_refresh),
    do: first_of_all(candidate_refresh, "contact_allocation_capacity_pack_summary")

  def contact_allocation_capacity_pack_summaries(candidate_refresh),
    do: all(candidate_refresh, "contact_allocation_capacity_pack_summary")

  def contact_allocation_provider_reservation_request_summary(candidate_refresh) do
    first_of_all(candidate_refresh, "contact_allocation_provider_reservation_request_summary")
  end

  def contact_allocation_provider_reservation_request_summaries(candidate_refresh),
    do: all(candidate_refresh, "contact_allocation_provider_reservation_request_summary")

  # Also the reports a contact allocation report embeds.
  def contact_contention(candidate_refresh) do
    first(candidate_refresh, [
      ["source_contact_contention_report"],
      ["contact_contention_report"],
      ["contact_allocation_report", "contact_contention_report"],
      ["source_contact_allocation_report", "contact_contention_report"]
    ])
  end

  def contact_contention_resolution(candidate_refresh) do
    first(candidate_refresh, [
      ["source_contact_contention_resolution_report"],
      ["contact_contention_resolution_report"],
      ["contact_allocation_report", "contact_contention_resolution_report"],
      ["source_contact_allocation_report", "contact_contention_resolution_report"]
    ])
  end

  def contact_contention_resolution_summary(candidate_refresh),
    do: first(candidate_refresh, "contact_contention_resolution_summary")

  def link_capacity(candidate_refresh), do: first(candidate_refresh, "link_capacity_report")

  def link_capacity_summary(candidate_refresh),
    do: first(candidate_refresh, "link_capacity_summary")

  def relay_data_path_summary(candidate_refresh),
    do: first(candidate_refresh, "relay_data_path_summary")

  def station_calendar_precedence_summary(candidate_refresh),
    do: first(candidate_refresh, "station_calendar_precedence_summary")

  def station_reservation(candidate_refresh),
    do: first(candidate_refresh, "station_reservation_report")

  def station_reservation_review_summary(candidate_refresh),
    do: first(candidate_refresh, "station_reservation_review_summary")

  def station_reservation_hold_import_readiness_summary(candidate_refresh),
    do: first(candidate_refresh, "station_reservation_hold_import_readiness_summary")

  def station_reservation_hold_summary(candidate_refresh),
    do: first(candidate_refresh, "station_reservation_hold_summary")

  def constraint(candidate_refresh), do: first(candidate_refresh, "constraint_report")

  def objective_satisfaction(candidate_refresh),
    do: first(candidate_refresh, "objective_satisfaction_report")

  def objective_tradeoff(candidate_refresh),
    do: first(candidate_refresh, "objective_tradeoff_report")

  def score_term(candidate_refresh), do: first(candidate_refresh, "score_term_report")
  def timeline_diff(candidate_refresh), do: first(candidate_refresh, "timeline_diff_report")

  def timeline_diff_summary(candidate_refresh),
    do: first(candidate_refresh, "timeline_diff_summary")

  def timeline_integrity(candidate_refresh),
    do: first(candidate_refresh, "timeline_integrity_report")

  def timeline_dependency_impact(candidate_refresh),
    do: first(candidate_refresh, "timeline_dependency_impact_summary")

  def timeline_lifecycle_state(candidate_refresh),
    do: first(candidate_refresh, "timeline_lifecycle_state_summary")

  def timeline_activity_precondition_summaries(candidate_refresh),
    do: all(candidate_refresh, "timeline_activity_precondition_summary")

  def timeline_activity_lifecycle_states(candidate_refresh),
    do: all(candidate_refresh, "timeline_activity_lifecycle_state")

  def timeline_activity_states(candidate_refresh) do
    all(candidate_refresh, [
      "source_timeline_activity_state",
      "timeline_activity_state",
      "source_timeline_activity_status_state",
      "timeline_activity_status_state",
      "source_timeline_activity_approval_state",
      "timeline_activity_approval_state"
    ])
  end

  def timeline_preservation_statuses(candidate_refresh),
    do: all(candidate_refresh, "timeline_preservation_status")

  def timeline_publication_summaries(candidate_refresh),
    do: all(candidate_refresh, "timeline_publication_summary")

  def timeline_preservation(candidate_refresh),
    do: first(candidate_refresh, "timeline_preservation_report")

  def timeline_transition_application(candidate_refresh),
    do: first(candidate_refresh, "timeline_transition_application_report")

  def timeline_transition_application_summary(candidate_refresh),
    do: first(candidate_refresh, "timeline_transition_application_summary")

  def operational_timeline(candidate_refresh),
    do: first(candidate_refresh, "operational_timeline_report")

  def command_window(candidate_refresh), do: first(candidate_refresh, "command_window_report")
  def maneuver_review(candidate_refresh), do: first(candidate_refresh, "maneuver_review_report")

  def schema_validation(candidate_refresh),
    do: first(candidate_refresh, "schema_validation_report")

  def schema_validation_batch(candidate_refresh),
    do: first(candidate_refresh, "schema_validation_batch_report")

  def model_acceptance(candidate_refresh),
    do: first(candidate_refresh, "model_acceptance_report")

  def validation_safety_case(candidate_refresh),
    do: first(candidate_refresh, "validation_safety_case_summary")

  def provider_counteroffer(candidate_refresh),
    do: first(candidate_refresh, "provider_counteroffer_report")

  def provider_counteroffer_review(candidate_refresh),
    do: first(candidate_refresh, "provider_counteroffer_review_summary")

  def provider_counteroffer_plan_impact(candidate_refresh),
    do: first(candidate_refresh, "provider_counteroffer_plan_impact_summary")

  def provider_counteroffer_import_readiness(candidate_refresh),
    do: first(candidate_refresh, "provider_counteroffer_import_readiness_summary")

  def resource_filter(candidate_refresh), do: direct(candidate_refresh, "resource_filter_report")

  def resource_filter_summary(candidate_refresh),
    do: first(candidate_refresh, "resource_filter_summary")

  def resource_projection_flow_summary(candidate_refresh),
    do: first(candidate_refresh, "resource_projection_flow_summary")

  def freshness(candidate_refresh), do: direct(candidate_refresh, "freshness_report")

  def operational_readiness(candidate_refresh) do
    source_report(
      candidate_refresh,
      "source_operational_readiness_report",
      "operational_readiness_report"
    )
  end

  def operational_import_eligibility(candidate_refresh),
    do: first(candidate_refresh, "operational_import_eligibility_summary")

  def operational_readiness_gate_summary(candidate_refresh),
    do: first(candidate_refresh, "operational_readiness_gate_summary")

  def operational_execution_boundary_summary(candidate_refresh),
    do: first(candidate_refresh, "operational_execution_boundary_summary")

  def operational_quality_gate_summary(candidate_refresh),
    do: first(candidate_refresh, "operational_quality_gate_summary")

  def operational_quality_gate_unavailable_resource_summary(candidate_refresh),
    do: first(candidate_refresh, "operational_quality_gate_unavailable_resource_summary")

  def operational_quality_gate_operator_training_summary(candidate_refresh),
    do: first(candidate_refresh, "operational_quality_gate_operator_training_summary")

  def operational_quality_gate_schema_validation_summary(candidate_refresh),
    do: first(candidate_refresh, "operational_quality_gate_schema_validation_summary")

  def operational_quality_gate_import_readiness_summary(candidate_refresh),
    do: first(candidate_refresh, "operational_quality_gate_import_readiness_summary")

  def quality_gate(candidate_refresh),
    do: source_report(candidate_refresh, "source_quality_gate_report", "quality_gate_report")

  def refresh_budget(candidate_refresh), do: direct(candidate_refresh, "refresh_budget_report")

  @doc """
  The first map of the source then canonical key (lists are not
  flattened), key-stringified.
  """
  def source_report(nil, _source_key, _canonical_key), do: nil

  def source_report(%{} = candidate_refresh, source_key, canonical_key) do
    candidate_refresh = ValueEncoding.stringify_keys(candidate_refresh)

    [Map.get(candidate_refresh, source_key), Map.get(candidate_refresh, canonical_key)]
    |> Enum.find(&is_map/1)
    |> stringified_map()
  end

  ## Candidate rejections

  def candidate_rejection_report(%{} = request) do
    request
    |> candidate_rejection_reports()
    |> List.first()
  end

  @doc "The mission state's candidate rejection reports, then the candidate refresh's."
  def candidate_rejection_reports(%{} = request) do
    mission_state_reports =
      request
      |> Map.get(:mission_state)
      |> CandidateReviewSourceReports.candidate_rejection_reports()
      |> Enum.map(fn {report, _source_path} -> report end)

    mission_state_reports ++
      candidate_refresh_rejection_reports(Map.get(request, :candidate_refresh))
  end

  @doc "The candidate refresh's rejection reports, read from it as given."
  def candidate_refresh_rejection_reports(nil), do: []

  def candidate_refresh_rejection_reports(%{} = candidate_refresh) do
    ["source_candidate_rejection_report", "candidate_rejection_report"]
    |> Enum.flat_map(&List.wrap(Map.get(candidate_refresh, &1)))
    |> Enum.filter(&is_map/1)
    |> Enum.map(&ValueEncoding.stringify_keys/1)
  end

  def rejected_candidate_ids(%{} = request) do
    request
    |> candidate_rejection_reports()
    |> candidate_rejection_rejected_candidate_ids()
    |> MapSet.new()
  end

  def candidate_rejection_rejected_candidate_ids(reports) do
    reports
    |> List.wrap()
    |> Enum.flat_map(fn report ->
      report
      |> ValueEncoding.stringify_keys()
      |> Map.get("rows", [])
      |> List.wrap()
    end)
    |> Enum.map(&ValueEncoding.stringify_keys/1)
    |> Enum.filter(&(Map.get(&1, "rejection_status", "rejected") == "rejected"))
    |> Enum.map(&CandidateRejectionPressureEvents.candidate_id/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end

  ## Warnings

  def refresh_warnings(nil), do: []

  def refresh_warnings(%{} = candidate_refresh) do
    freshness_warnings =
      case freshness(candidate_refresh) do
        %{"status" => "stale"} ->
          [
            "candidate refresh freshness policy marked the snapshot, horizon, or state quality stale"
          ]

        %{"status" => "unknown"} ->
          ["candidate refresh freshness could not be fully evaluated"]

        _report ->
          []
      end

    source_warnings =
      candidate_refresh
      |> Map.get("warnings", [])
      |> List.wrap()
      |> Enum.filter(&is_binary/1)

    Enum.uniq(freshness_warnings ++ source_warnings)
  end

  ## Collection

  defp field(nil, _key, :maps), do: []
  defp field(nil, _key, _shape), do: nil

  defp field(%{} = candidate_refresh, key, shape) do
    value = candidate_refresh |> ValueEncoding.stringify_keys() |> Map.get(key)

    case {shape, value} do
      {:map, %{} = map} ->
        map

      {:non_empty_map, map} when map == %{} ->
        nil

      {:non_empty_map, %{} = map} ->
        map

      {:list, list} when is_list(list) ->
        list

      {:maps, value} ->
        value
        |> List.wrap()
        |> Enum.filter(&is_map/1)
        |> Enum.map(&ValueEncoding.stringify_keys/1)

      {_shape, _value} ->
        nil
    end
  end

  # A report key stands for its `source_` key then itself; paths are key
  # lists.
  defp first(nil, _report), do: nil

  defp first(%{} = candidate_refresh, report) do
    candidate_refresh = ValueEncoding.stringify_keys(candidate_refresh)

    report
    |> paths()
    |> Enum.flat_map(&List.wrap(get_in(candidate_refresh, &1)))
    |> Enum.find(&is_map/1)
    |> stringified_map()
  end

  defp all(nil, _report), do: []

  defp all(%{} = candidate_refresh, report) do
    candidate_refresh = ValueEncoding.stringify_keys(candidate_refresh)

    report
    |> paths()
    |> Enum.flat_map(&List.wrap(get_in(candidate_refresh, &1)))
    |> Enum.filter(&is_map/1)
    |> Enum.map(&ValueEncoding.stringify_keys/1)
  end

  defp first_of_all(nil, _report), do: nil

  defp first_of_all(%{} = candidate_refresh, report),
    do: candidate_refresh |> all(report) |> List.first()

  defp direct(nil, _key), do: nil

  defp direct(%{} = candidate_refresh, key),
    do: candidate_refresh |> Map.get(key) |> stringified_map()

  defp paths(key) when is_binary(key), do: [["source_" <> key], [key]]
  defp paths(keys), do: Enum.map(keys, &List.wrap/1)

  defp stringified_map(%{} = map), do: ValueEncoding.stringify_keys(map)
  defp stringified_map(_value), do: nil
end
