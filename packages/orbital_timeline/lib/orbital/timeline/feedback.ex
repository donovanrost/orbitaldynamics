defmodule Orbital.Timeline.Feedback do
  @moduledoc """
  Reconciles planned timeline activities with realized feedback rows.

  This is an artifact helper only. It compares identifiers, status, and timing
  fields so repair and operator-review flows can reason about execution feedback
  without mutating schedules or executing commands.
  """

  @schema_contract "timeline_feedback_report.v2"
  @frequencies ~w(status feedback_kind match_strategy scheduler_handoff_status planned_protection_decision)
  @summary_counts ~w(execution_uncertainty_declared_count execution_uncertainty_missing_count operational_feedback_excluded_count)
  @source_counts Enum.map(@frequencies, &(&1 <> "_counts")) ++ @summary_counts
  @totals ~w(row_count duplicate_realized_match_count duplicate_realized_feedback_count ambiguous_timeline_match_count ambiguous_timeline_feedback_count) ++
            @summary_counts
  @activity_state_schema_contract "timeline_activity_state.v2"
  @report_statuses Orbital.Timeline.FeedbackVocabulary.report_statuses()
  @match_strategies Orbital.Timeline.FeedbackVocabulary.match_strategies()
  @planned_protection_decisions Orbital.Timeline.FeedbackVocabulary.planned_protection_decisions()
  @realized_terminal_statuses Orbital.Timeline.FeedbackVocabulary.realized_terminal_statuses()
  @realized_completion_statuses ~w(completed executed)
  @realized_failure_statuses ~w(missed failed canceled cancelled rejected)
  @realized_feedback_match_statuses ~w(matched)
  @lifecycle_event_realized_statuses %{
    "approve" => "approved",
    "reject" => "rejected",
    "lock" => "locked",
    "start_execution" => "executing",
    "record_execution" => "executed",
    "record_completion" => "completed",
    "record_partial" => "partial",
    "record_failure" => "failed",
    "record_miss" => "missed",
    "delay" => "delayed",
    "cancel" => "canceled"
  }
  @command_contact_directions ~w(command uplink)
  @stable_id_validation Orbital.Artifact.StableIdValidation
  @provider_result_map_value_keys ~w(result results outcome outcomes status state disposition provider_result provider_results provider_outcome provider_outcomes provider_status provider_state provider_code code reason reasons message messages error errors details metadata provider diagnostics)
  @realized_status_policy {
    @realized_terminal_statuses,
    @realized_feedback_match_statuses,
    @lifecycle_event_realized_statuses
  }

  alias Orbital.Timeline
  require Orbital.Activity.Timeline.Sparse, as: Sparse

  alias Orbital.Timeline.Feedback.{
    ActivityState,
    ArtifactValue,
    ExecutionUncertainty,
    FeedbackAggregation,
    LinkContext,
    OperationalContext,
    OperationalFeedbackExclusion,
    OperationalFeedbackProvenance,
    OperationalFeedbackSummary,
    ProviderResult,
    ReconciliationCommunicationsEvidence,
    ReconciliationIdentity,
    ReconciliationLifecycleEvidence,
    ReconciliationObservationEvidence,
    ReconciliationOutcomeEvidence,
    ReconciliationPlanEvidence,
    ReconciliationRealizedIngressEvidence,
    ReconciliationResourceEvidence,
    ReconciliationStationCalendarEvidence,
    ReconciliationTimingEvidence,
    RealizedFeedbackValidation,
    RealizedIdentity,
    RealizedStatus,
    StationCalendarContext,
    SuccessFactor,
    ThermalContext,
    Throughput
  }

  @doc """
  Declares the feedback reconciliation model and known limits.
  """
  def capabilities do
    %{
      artifact_contract: @schema_contract,
      activity_state_artifact_contract: @activity_state_schema_contract,
      model: :planned_vs_realized_activity_reconciliation,
      validation_level: :artifact_contract,
      planned_key: :id,
      realized_key: :id,
      report_statuses: @report_statuses,
      feedback_kinds: Timeline.capabilities().operational_kinds,
      match_strategies: @match_strategies,
      scheduler_handoff_statuses: Timeline.capabilities().scheduler_handoff_statuses,
      planned_protection_decisions: @planned_protection_decisions,
      supported_realized_statuses: @realized_terminal_statuses,
      realized_completion_statuses: @realized_completion_statuses,
      realized_failure_statuses: @realized_failure_statuses,
      realized_feedback_match_statuses: @realized_feedback_match_statuses,
      lifecycle_event_realized_statuses: @lifecycle_event_realized_statuses,
      station_capacity_fraction_paths: StationCalendarContext.capacity_fraction_paths(),
      station_capacity_percent_paths: StationCalendarContext.capacity_percent_paths(),
      station_capacity_value_paths: StationCalendarContext.capacity_value_path_metadata(),
      source_station_capacity_fraction_paths: StationCalendarContext.capacity_fraction_paths(),
      source_station_capacity_percent_paths: StationCalendarContext.capacity_percent_paths(),
      source_station_capacity_value_paths: StationCalendarContext.capacity_value_path_metadata(),
      command_contact_directions: @command_contact_directions,
      provider_result_map_value_keys: @provider_result_map_value_keys,
      feedback_helpers: [
        :reconciliation,
        :operational_feedback,
        :activity_state,
        :normalize_realized_activity,
        :normalize_realized_activities
      ],
      public_facades: [
        :reconcile_timeline_feedback,
        :timeline_operational_feedback,
        :timeline_activity_state,
        :normalize_realized_timeline_activity,
        :normalize_realized_timeline_activities
      ],
      row_semantics: [
        :report_status,
        :report_status_counts,
        :feedback_kind,
        :feedback_kind_counts,
        :match_strategy,
        :match_strategy_counts,
        :activity_state,
        :activity_state_count_maps,
        :normalized_realized_activity,
        :normalized_realized_activity_list,
        :duplicate_realized_feedback,
        :duplicate_realized_match_count,
        :duplicate_realized_feedback_count,
        :ambiguous_planned_timeline_match,
        :ambiguous_timeline_match_count,
        :ambiguous_timeline_feedback_count,
        :command_contact_directions,
        :command_success,
        :contact_success,
        :contact_success_factor,
        :throughput_delta_mb,
        :command_success_factor,
        :observation_success_factor,
        :maneuver_success_factor,
        :maneuver_result,
        :maneuver_delta_v_feedback,
        :execution_uncertainty,
        :execution_uncertainty_declared_count,
        :execution_uncertainty_missing_count,
        :data_volume_delta_mb,
        :downlink_demand_mb,
        :downlink_demand_sources,
        :target_priority_overrides,
        :resource_margin_overrides,
        :resource_availability_overrides,
        :resource_feedback_context,
        :feedback_status,
        :realized_completion_statuses,
        :realized_failure_statuses,
        :realized_feedback_match_statuses,
        :lifecycle_event_status_derivation,
        :feedback_weight,
        :completed_fraction_feedback_factor,
        :product_identity,
        :observation_quality_context,
        :pointing_context,
        :attitude_context,
        :link_profile_context,
        :link_quality_context,
        :lighting_context,
        :thermal_context,
        :resource_identity,
        :timing_delta_s,
        :timing_variance_threshold,
        :contact_identity_match_status,
        :observation_identity_match_status,
        :normalized_provider_feedback_scalars,
        :provider_result_map_value_keys,
        :actual_data_rate_throughput_derivation,
        :scheduler_handoff_identity,
        :scheduler_handoff_status,
        :scheduler_handoff_status_counts,
        :realized_provider_provenance,
        :realized_source_quality,
        :activity_state_realized_provider_counts,
        :activity_state_realized_source_quality_counts,
        :activity_state_realized_trust_boundary_status,
        :station_calendar_capacity_fraction_context,
        :station_calendar_capacity_percent_aliases,
        :station_calendar_reservation_expiration_context,
        :station_capacity_value_paths,
        :source_station_capacity_value_paths,
        :derived_operational_feedback,
        :operational_feedback_provenance,
        :operational_feedback_source_counts,
        :operational_feedback_input_keys,
        :operational_feedback_realized_activity_count,
        :operational_feedback_trust_boundary_status,
        :operational_feedback_source_quality_counts,
        :operational_feedback_exclusion,
        :operational_feedback_excluded_count,
        :operator_review_package,
        :planned_protection_decision,
        :planned_protection_decision_counts,
        :timeline_protection_evidence,
        :timeline_integrity_review,
        :invalid_activity_input_review,
        :invalid_realized_feedback_input_review,
        :invalid_realized_feedback_unit_interval_review
      ],
      known_limits: Orbital.Timeline.FeedbackVocabulary.known_limits()
    }
  end

  @doc """
  Builds a deterministic feedback reconciliation report: planned and realized
  rows matched, with their summaries, without the operator review package and
  scheduler handoff manifest that `Orbital.Review.TimelineFeedbackReport.reconcile/3`
  adds to make a complete `timeline_feedback_report.v2`.
  """
  def reconciliation(planned_activities, realized_activities, opts \\ [])

  def reconciliation(planned_activities, realized_activities, opts)
      when is_list(planned_activities) and is_list(realized_activities) and is_list(opts) do
    source = fn _pass, _revision -> Stream.map(realized_activities, &{&1, nil}) end
    # Retaining every report row makes binary-triggered full sweeps more
    # expensive than in the streaming fold. Allow more transient bytes here.
    {report, rows} = reduce(planned_activities, source, [], &[&1 | &2], opts, 64)
    Map.put(report, "rows", Enum.sort_by(rows, & &1["activity_id"]))
  end

  def reconciliation(_, _, _),
    do: raise(ArgumentError, "planned and realized activities must be lists")

  @doc false
  def reduce(activities, source, initial, sink, opts),
    do: reduce(activities, source, initial, sink, opts, 8)

  defp reduce(activities, source, initial, sink, opts, binary_budget_mib) do
    # Short-lived JSON chunks and canonical bytes can trigger binary heap
    # collections that repeatedly copy the entire live plan and index. Allow
    # transient binaries between collections without reserving a larger heap.
    {:garbage_collection, settings} = Process.info(self(), :garbage_collection)
    previous = settings[:min_bin_vheap_size]
    floor = div(binary_budget_mib * 1024 * 1024, :erlang.system_info(:wordsize))

    if previous < floor do
      Process.flag(:min_bin_vheap_size, floor)

      try do
        reconcile_rows(activities, source, initial, sink, opts)
      after
        Process.flag(:min_bin_vheap_size, previous)
      end
    else
      reconcile_rows(activities, source, initial, sink, opts)
    end
  end

  defp reconcile_rows(activities, source, initial, sink, opts) do
    validate_missing_dependencies? = Keyword.get(opts, :validate_missing_dependencies?, false)
    timing_variance_threshold_s = timing_variance_threshold(opts)

    normalized =
      Orbital.Activity.Timeline.Normalize.normalize_activities(activities,
        validate_missing_dependencies?: validate_missing_dependencies?
      )

    revision =
      if opts[:pin_plan],
        do: Orbital.Timeline.Transitions.RevisionReplay.normalized_revision_id(normalized)

    planned = normalize_planned_rows(activities, normalized)
    plan = {Map.new(planned, &{&1["id"], &1}), planned_by_timeline_id(planned)}

    {index, digests, n} =
      source.(:index, revision)
      |> Stream.with_index(1)
      |> Enum.reduce({%{}, [], 0}, fn {{input, digest}, i}, {index, hashes, _} ->
        key = match_key(input, i, plan)
        {Map.update(index, key, {1, i}, fn {n, _} -> {n + 1, i} end), [{digest, key} | hashes], i}
      end)

    specs = OperationalFeedbackSummary.trust_specs(operational_feedback_summary_config())

    start =
      {counts(), OperationalFeedbackSummary.new(specs), OperationalFeedbackProvenance.new(),
       initial}

    emit = fn key, matches, acc ->
      row = reconciliation_row(key, elem(plan, 0), matches, timing_variance_threshold_s)
      fold(row, acc, specs, sink)
    end

    {acc, _, remaining} =
      source.(:emit, revision)
      |> Stream.with_index(1)
      |> Enum.reduce({start, %{}, Enum.reverse(digests)}, fn {{input, digest}, i},
                                                             {acc, groups, hashes} ->
        case hashes do
          [{^digest, key} | rest] ->
            raw = {input, i}

            case Map.fetch!(index, key) do
              {1, _} ->
                {emit.(key, [matched_row(raw, plan)], acc), groups, rest}

              {_, ^i} ->
                {previous, groups} = Map.pop!(groups, key)

                matches =
                  [raw | previous] |> Enum.map(&matched_row(&1, plan)) |> Enum.sort_by(& &1["id"])

                {emit.(key, matches, acc), groups, rest}

              _ ->
                {acc, Map.update(groups, key, [raw], &[raw | &1]), rest}
            end

          _ ->
            throw({:changed_feedback_source, i})
        end
      end)

    if remaining != [], do: throw({:changed_feedback_source, n - length(remaining) + 1})

    {counts, summary, provenance, result} =
      elem(plan, 0)
      |> Map.keys()
      |> Enum.reject(&Map.has_key?(index, &1))
      |> Enum.sort()
      |> Enum.reduce(acc, &emit.(&1, [], &2))

    feedback = OperationalFeedbackSummary.finish(summary)

    source_counts =
      Map.new(@source_counts, fn key ->
        {if(key == "status_counts", do: "source_report_status_counts", else: "source_" <> key),
         counts[key]}
      end)

    origin =
      OperationalFeedbackProvenance.build(provenance, feedback, source_counts, @schema_contract)

    report =
      %{
        "schema_contract" => @schema_contract,
        "model" => "planned_vs_realized_activity_reconciliation",
        "planned_count" => length(activities),
        "realized_count" => n,
        "operational_feedback" => feedback,
        "model_limits" => model_limits(),
        "assumptions" =>
          %{
            "identity_match" =>
              "planned.id matches realized.planned_activity_id, realized.timeline_id, or realized.id; duplicate planned timeline identities are review-gated as ambiguous",
            "timing_delta" => "actual time minus planned time when both are declared",
            "boundary" => "report_only_no_schedule_mutation",
            "dependency_model" =>
              "planned dependencies and exclusivity are checked inside the artifact when referenced rows are present; missing dependency checks are opt-in and schedules are not mutated",
            "missing_dependency_validation" =>
              if(validate_missing_dependencies?, do: "enabled", else: "disabled")
          }
          |> maybe_put("timing_variance_threshold_s", timing_variance_threshold_s)
      }
      |> Map.merge(counts)
      |> maybe_put("operational_feedback_provenance", origin)

    {report, result}
  end

  defp matched_row(raw, {ids, timelines}) do
    row = realized_input_to_row(raw)
    {key, strategy, ambiguity} = realized_match(row, ids, timelines)

    row
    |> Map.put("match_strategy", strategy)
    |> Map.merge(ambiguity || %{})
    |> put_realized_match_context(key, strategy, ambiguity)
  end

  defp match_key(%{"manifest_id" => _, "planned_activity_id" => id}, _, _), do: id

  defp match_key(input, i, {ids, timelines}) do
    {id, _, _} = realized_match(match_identity(input, i), ids, timelines)
    id
  end

  # Derive only the fields used by realized_match/3. Invalid review inputs
  # use the same synthetic identity as the full row builder.
  defp match_identity(input, i) when is_map(input) do
    activity = stringify_keys(input)

    case realized_issue(activity) do
      nil ->
        %{
          "id" => realized_id!(activity),
          "planned_activity_id" => identifier(activity, "planned_activity_id"),
          "timeline_id" => identifier(activity, "timeline_id")
        }

      reason ->
        invalid_realized_row(activity, i, reason)
    end
  end

  defp match_identity(input, i), do: realized_input_to_row({input, i})

  defp counts do
    Map.merge(Map.new(@frequencies, &{&1 <> "_counts", %{}}), Map.new(@totals, &{&1, 0}))
  end

  defp fold(row, {counts, summary, provenance, result}, specs, sink) do
    counts =
      Enum.reduce(@frequencies, counts, fn key, acc ->
        case row[key] do
          nil ->
            acc

          value ->
            Map.update!(acc, key <> "_counts", &Map.update(&1, value, 1, fn n -> n + 1 end))
        end
      end)

    duplicates = Map.get(row, "realized_match_count", 1) - 1
    ambiguous = Map.get(row, "ambiguous_planned_match_count", 0)

    counts =
      counts
      |> increment("row_count", 1)
      |> increment("duplicate_realized_match_count", duplicates > 0)
      |> increment("duplicate_realized_feedback_count", duplicates)
      |> increment(
        "ambiguous_timeline_match_count",
        row["match_strategy"] == "ambiguous_timeline_id"
      )
      |> increment("ambiguous_timeline_feedback_count", if(ambiguous > 1, do: ambiguous, else: 0))
      |> increment(
        "execution_uncertainty_declared_count",
        row["execution_uncertainty_status"] == "declared"
      )
      |> increment(
        "execution_uncertainty_missing_count",
        row["execution_uncertainty_status"] == "missing"
      )
      |> increment("operational_feedback_excluded_count", FeedbackAggregation.excluded?(row))

    {counts, OperationalFeedbackSummary.add(summary, row, specs),
     OperationalFeedbackProvenance.add(provenance, row, specs), sink.(row, result)}
  end

  defp increment(map, _, x) when x in [false, 0], do: map
  defp increment(map, key, true), do: increment(map, key, 1)
  defp increment(map, key, n), do: Map.update!(map, key, &(&1 + n))

  @doc """
  Normalizes one realized activity feedback row into the report-compatible shape.

  This exposes the same artifact-only realized feedback normalization used by
  `reconciliation/3` without requiring callers to build a planned-vs-realized report.
  """
  def normalize_realized_activity(activity, opts \\ [])

  def normalize_realized_activity(activity, opts) when is_map(activity) do
    sequence = Keyword.get(opts, :sequence, 1)
    realized_input_to_row({activity, sequence})
  end

  def normalize_realized_activity(_activity, _opts),
    do: raise(ArgumentError, "realized activity must be a map")

  @doc """
  Normalizes realized activity feedback rows into report-compatible rows.
  """
  def normalize_realized_activities(activities, opts \\ [])

  def normalize_realized_activities(activities, _opts) when is_list(activities) do
    normalize_realized_rows(activities)
  end

  def normalize_realized_activities(_activities, _opts),
    do: raise(ArgumentError, "realized activities must be a list")

  @doc """
  Normalizes one planned activity and one realized feedback row into a compact
  artifact-only activity state.

  The state is derived from the same reconciliation engine as
  `reconciliation/3`. It is useful for adapter boundaries that need normalized
  planned/realized state, status transition, protection, and review evidence
  without building a full timeline feedback artifact.
  """
  def activity_state(planned_activity, realized_activity, opts \\ [])

  def activity_state(nil, nil, _opts) do
    raise ArgumentError, "planned or realized activity is required"
  end

  def activity_state(planned_activity, realized_activity, opts) when is_list(opts) do
    planned = optional_activity_state_input(planned_activity, "planned activity")
    realized = optional_activity_state_input(realized_activity, "realized activity")

    report = reconciliation(planned, realized, opts)
    rows = Map.get(report, "rows", [])
    lifecycle_state = Timeline.activity_lifecycle_state(planned_activity, realized_activity)

    ActivityState.build(rows, lifecycle_state, model_limits())
  end

  def activity_state(_planned_activity, _realized_activity, _opts) do
    raise ArgumentError, "activity state options must be a keyword list"
  end

  defp optional_activity_state_input(nil, _label), do: []
  defp optional_activity_state_input(%{} = activity, _label), do: [activity]

  defp optional_activity_state_input(_activity, label) do
    raise ArgumentError, "#{label} must be a map or nil"
  end

  defp timing_variance_threshold(opts) do
    case Keyword.get(opts, :timing_variance_threshold_s) do
      value when is_number(value) and value >= 0.0 -> value * 1.0
      _value -> nil
    end
  end

  @doc """
  Derives normalized operational feedback from a timeline feedback report or row list.

  The returned map is shaped for the V3 strategy `operational_feedback` input:
  contact and station-throughput feedback are keyed by ground station, command
  and maneuver feedback by activity, and observation feedback by target. It is
  deterministic and artifact-only; it does not mutate schedules or execute
  workflow.
  """
  def operational_feedback(%{"rows" => rows}) when is_list(rows), do: operational_feedback(rows)

  def operational_feedback(%{rows: rows}) when is_list(rows), do: operational_feedback(rows)

  def operational_feedback(rows) when is_list(rows) do
    OperationalFeedbackSummary.build(rows, operational_feedback_summary_config())
  end

  def operational_feedback(_report_or_rows),
    do: raise(ArgumentError, "timeline feedback report or rows are required")

  defp operational_feedback_summary_config do
    %{
      realized_completion_statuses: @realized_completion_statuses,
      realized_failure_statuses: @realized_failure_statuses,
      provider_result_map_value_keys: @provider_result_map_value_keys
    }
  end

  defp model_limits do
    capabilities()
    |> Map.fetch!(:known_limits)
    |> Enum.map(&Atom.to_string/1)
  end

  defp normalize_realized_rows(rows) do
    rows
    |> Enum.with_index(1)
    |> Enum.map(&realized_input_to_row/1)
    |> Enum.sort_by(& &1["id"])
  end

  defp realized_issue(activity) do
    realized_input_identity_issue(activity) ||
      if not realized_status_supported?(activity), do: invalid_realized_status_reason(activity)
  end

  defp realized_input_to_row({%{} = activity, sequence}) do
    source_activity = stringify_keys(activity)

    case realized_issue(source_activity) do
      nil ->
        {feedback_activity, invalid_sections} =
          source_activity
          |> normalize_realized_activity_direction_alias()
          |> RealizedFeedbackValidation.sanitize()

        realized_row(feedback_activity, source_activity, invalid_sections)

      reason ->
        invalid_realized_row(source_activity, sequence, reason)
    end
  end

  defp realized_input_to_row({activity, sequence}) do
    invalid_realized_row(
      %{"raw_input" => inspect(activity)},
      sequence,
      "invalid_realized_feedback_shape"
    )
  end

  defp normalize_realized_activity_direction_alias(%{} = activity) do
    case Map.get(activity, "direction") do
      direction when is_binary(direction) ->
        case Timeline.normalize_contact_direction(direction) do
          nil -> Map.delete(activity, "direction")
          normalized -> Map.put(activity, "direction", normalized)
        end

      _direction ->
        activity
    end
  end

  defp normalize_planned_rows(rows, normalized_timeline_rows) do
    # Only ambiguous timeline groups and the final output need ordering.
    Enum.zip_with(rows, normalized_timeline_rows, fn activity, timeline_row ->
      activity = planned_activity_for_timeline_row(activity, timeline_row)
      planned_row(activity, timeline_row)
    end)
  end

  defp planned_activity_for_timeline_row(_activity, %{"invalid_activity_input" => true} = row),
    do: Map.get(row, "source_activity", %{})

  defp planned_activity_for_timeline_row(activity, _timeline_row),
    do: planned_activity_to_map(activity)

  defp planned_activity_to_map(%Orbital.Activity{} = activity) do
    activity
    |> Orbital.Activity.to_map()
    |> stringify_keys()
  end

  defp planned_activity_to_map(%{} = activity), do: stringify_keys(activity)

  defp planned_row(_activity, %{"invalid_activity_input" => true} = timeline_row) do
    source_activity = Map.get(timeline_row, "source_activity", %{})

    %{
      "id" => Map.get(timeline_row, "activity_id"),
      "type" => "invalid_activity_input",
      "source_activity" => source_activity,
      "status" => "invalid",
      "starts_at_s" => source_activity_value(source_activity, "starts_at_s", "start_s"),
      "ends_at_s" => source_activity_value(source_activity, "ends_at_s", "end_s"),
      "timeline_id" => Map.get(timeline_row, "timeline_id"),
      "timeline_identity" => Map.get(timeline_row, "timeline_identity"),
      "operational_kind" => Map.get(timeline_row, "operational_kind"),
      "direction" => Map.get(source_activity, "direction"),
      "ground_station_id" =>
        Map.get(source_activity, "ground_station_id") || Map.get(source_activity, "station_id"),
      "target_id" => Map.get(source_activity, "target_id"),
      "resource_id" => first_identifier(source_activity, ["resource_id", "resource"]),
      "source_window_id" =>
        Map.get(source_activity, "source_window_id") ||
          get_in(source_activity, ["source_window", "id"]),
      "source_window_type" => get_in(source_activity, ["source_window", "type"]),
      "dependency_activity_ids" => Map.get(timeline_row, "dependency_activity_ids"),
      "dependency_timeline_ids" => Map.get(timeline_row, "dependency_timeline_ids"),
      "exclusive_with_activity_ids" => Map.get(timeline_row, "exclusive_with_activity_ids"),
      "exclusive_with_timeline_ids" => Map.get(timeline_row, "exclusive_with_timeline_ids"),
      "scheduler_handoff_status" => Map.get(timeline_row, "scheduler_handoff_status"),
      "scheduler_handoff_type" => Map.get(timeline_row, "scheduler_handoff_type"),
      "scheduler_handoff_id" => Map.get(timeline_row, "scheduler_handoff_id"),
      "scheduler_handoff_contract" => Map.get(timeline_row, "scheduler_handoff_contract"),
      "has_scheduler_handoff" => Map.get(timeline_row, "has_scheduler_handoff"),
      "required_operator_action" => Map.get(timeline_row, "required_operator_action"),
      "operator_action_reason" => Map.get(timeline_row, "operator_action_reason"),
      "timeline_integrity_status" => Map.get(timeline_row, "timeline_integrity_status"),
      "timeline_integrity_issue_count" => Map.get(timeline_row, "timeline_integrity_issue_count"),
      "timeline_integrity_issue_types" => Map.get(timeline_row, "timeline_integrity_issue_types"),
      "timeline_integrity_issues" => Map.get(timeline_row, "timeline_integrity_issues"),
      "missing_dependency_activity_ids" =>
        Map.get(timeline_row, "missing_dependency_activity_ids"),
      "missing_dependency_timeline_ids" =>
        Map.get(timeline_row, "missing_dependency_timeline_ids"),
      "dependency_cycle_activity_ids" => Map.get(timeline_row, "dependency_cycle_activity_ids"),
      "dependency_cycle_timeline_ids" => Map.get(timeline_row, "dependency_cycle_timeline_ids"),
      "dependency_order_violation_activity_ids" =>
        Map.get(timeline_row, "dependency_order_violation_activity_ids"),
      "dependency_order_violation_timeline_ids" =>
        Map.get(timeline_row, "dependency_order_violation_timeline_ids"),
      "exclusivity_violation_activity_ids" =>
        Map.get(timeline_row, "exclusivity_violation_activity_ids"),
      "exclusivity_violation_timeline_ids" =>
        Map.get(timeline_row, "exclusivity_violation_timeline_ids"),
      "exclusivity_violation_group" => Map.get(timeline_row, "exclusivity_violation_group"),
      "source_activity_context" => Map.get(timeline_row, "activity_context"),
      "invalid_activity_input" => true,
      "invalid_activity_input_reason" => Map.get(timeline_row, "invalid_activity_input_reason")
    }
    |> compact_map()
  end

  defp planned_row(activity, timeline_row) do
    activity_id = required_id!(activity, "id")

    shared =
      link_context(activity)
      |> Map.merge(station_calendar_context(activity))
      |> Map.merge(activity_execution_uncertainty_context(activity))
      |> Map.merge(operational_context(activity))
      |> Map.merge(thermal_context(activity))
      |> Map.merge(planned_product_context(activity))

    Sparse.map(%{
      "normalized_status" => timeline_row["status"],
      "approval_status" => timeline_row["approval_status"],
      "approved" => timeline_row["approved"],
      "locked" => timeline_row["locked"],
      "id" => activity_id,
      "type" => Map.get(activity, "type"),
      "source_activity" => activity,
      "status" => Map.get(activity, "status"),
      "starts_at_s" =>
        Map.get(timeline_row, "starts_at_s") ||
          first_number(activity, ["starts_at_s", "start_s"]),
      "ends_at_s" =>
        Map.get(timeline_row, "ends_at_s") ||
          first_number(activity, ["ends_at_s", "end_s"]),
      "timeline_id" => Map.get(timeline_row, "timeline_id"),
      "timeline_identity" => Map.get(timeline_row, "timeline_identity"),
      "operational_kind" => Map.get(timeline_row, "operational_kind"),
      "direction" => Map.get(timeline_row, "direction"),
      "ground_station_id" => Map.get(timeline_row, "ground_station_id"),
      "spacecraft_id" => activity_spacecraft_id(activity),
      "target_id" => Map.get(timeline_row, "target_id"),
      "resource_id" => first_identifier(activity, ["resource_id", "resource"]),
      "target_priority" =>
        first_number(activity, ["target_priority", ["metadata", "target_priority"]]),
      "source_window_id" => Map.get(timeline_row, "source_window_id"),
      "source_window_type" => Map.get(timeline_row, "source_window_type"),
      "contact_success_factor" =>
        first_unit_interval_number(activity, [
          "contact_success_factor",
          ["metadata", "contact_success_factor"],
          ["throughput_model", "contact_success_factor"]
        ]),
      "contact_success_factor_source" =>
        Map.get(activity, "contact_success_factor_source") ||
          get_in(activity, ["metadata", "contact_success_factor_source"]) ||
          get_in(activity, ["throughput_model", "confidence_source"]),
      "command_success_factor" =>
        first_unit_interval_number(activity, [
          "command_success_factor",
          ["metadata", "command_success_factor"]
        ]),
      "command_success_factor_source" =>
        Map.get(activity, "command_success_factor_source") ||
          get_in(activity, ["metadata", "command_success_factor_source"]),
      "observation_success_factor" => realized_observation_success_factor(activity),
      "observation_success_factor_source" => realized_observation_success_factor_source(activity),
      "observation_success" => Map.get(activity, "observation_success"),
      "observation_result" =>
        provider_result_artifact_value(Map.get(activity, "observation_result")),
      "feedback_weight" => normalized_feedback_weight(activity),
      "feedback_weight_source" => normalized_feedback_weight_source(activity),
      "maneuver_success_factor" =>
        first_unit_interval_number(activity, [
          "maneuver_success_factor",
          ["metadata", "maneuver_success_factor"]
        ]),
      "maneuver_success_factor_source" =>
        Map.get(activity, "maneuver_success_factor_source") ||
          get_in(activity, ["metadata", "maneuver_success_factor_source"]),
      "delta_v_km_s" => maneuver_delta_v(activity),
      "delta_v_magnitude_km_s" => vector_norm(maneuver_delta_v(activity)),
      "dependency_activity_ids" => Map.get(timeline_row, "dependency_activity_ids"),
      "dependency_timeline_ids" => Map.get(timeline_row, "dependency_timeline_ids"),
      "exclusive_with_activity_ids" => Map.get(timeline_row, "exclusive_with_activity_ids"),
      "exclusive_with_timeline_ids" => Map.get(timeline_row, "exclusive_with_timeline_ids"),
      "scheduler_handoff_status" => Map.get(timeline_row, "scheduler_handoff_status"),
      "scheduler_handoff_type" => Map.get(timeline_row, "scheduler_handoff_type"),
      "scheduler_handoff_id" => Map.get(timeline_row, "scheduler_handoff_id"),
      "scheduler_handoff_contract" => Map.get(timeline_row, "scheduler_handoff_contract"),
      "has_scheduler_handoff" => Map.get(timeline_row, "has_scheduler_handoff"),
      "required_operator_action" => Map.get(timeline_row, "required_operator_action"),
      "operator_action_reason" => Map.get(timeline_row, "operator_action_reason"),
      "superseded_required_operator_action" =>
        Map.get(timeline_row, "superseded_required_operator_action"),
      "superseded_operator_action_reason" =>
        Map.get(timeline_row, "superseded_operator_action_reason"),
      "timeline_integrity_status" => Map.get(timeline_row, "timeline_integrity_status"),
      "timeline_integrity_issue_count" => Map.get(timeline_row, "timeline_integrity_issue_count"),
      "timeline_integrity_issue_types" => Map.get(timeline_row, "timeline_integrity_issue_types"),
      "timeline_integrity_issues" => Map.get(timeline_row, "timeline_integrity_issues"),
      "missing_dependency_activity_ids" =>
        Map.get(timeline_row, "missing_dependency_activity_ids"),
      "missing_dependency_timeline_ids" =>
        Map.get(timeline_row, "missing_dependency_timeline_ids"),
      "dependency_cycle_activity_ids" => Map.get(timeline_row, "dependency_cycle_activity_ids"),
      "dependency_cycle_timeline_ids" => Map.get(timeline_row, "dependency_cycle_timeline_ids"),
      "dependency_order_violation_activity_ids" =>
        Map.get(timeline_row, "dependency_order_violation_activity_ids"),
      "dependency_order_violation_timeline_ids" =>
        Map.get(timeline_row, "dependency_order_violation_timeline_ids"),
      "exclusivity_violation_activity_ids" =>
        Map.get(timeline_row, "exclusivity_violation_activity_ids"),
      "exclusivity_violation_timeline_ids" =>
        Map.get(timeline_row, "exclusivity_violation_timeline_ids"),
      "exclusivity_violation_group" => Map.get(timeline_row, "exclusivity_violation_group"),
      "source_activity_context" =>
        source_activity_context(activity_id, activity, timeline_row, shared),
      "planned_data_volume_mb" => planned_data_volume_mb(activity),
      "estimated_throughput_mb" =>
        first_number(activity, [
          "estimated_throughput_mb",
          "estimated_downlink_mb",
          ["metadata", "estimated_throughput_mb"],
          ["metadata", "estimated_downlink_mb"],
          ["throughput_model", "estimated_throughput_mb"]
        ])
    })
    |> Map.merge(shared)
  end

  defp realized_row(activity, source_activity, invalid_sections) do
    status = realized_status(activity)
    id = realized_id!(activity)

    planned_id =
      identifier(activity, "planned_activity_id")

    timeline_id =
      identifier(activity, "timeline_id")

    context = realized_activity_context(id, planned_id, timeline_id, status, activity)

    context
    |> Map.drop(["activity_id", "activity_type"])
    |> Map.merge(%{
      "id" => id,
      "source_activity" => source_activity || activity,
      "realized_activity_id" =>
        identifier(activity, "id") || identifier(activity, "realized_activity_id"),
      "type" => activity["type"],
      "observation_success" => activity["observation_success"],
      "observation_result" => provider_result_artifact_value(activity["observation_result"]),
      "realized_activity_context" => context
    })
    |> compact_map()
    |> put_invalid_realized_feedback_sections(invalid_sections)
  end

  defp invalid_realized_row(source_activity, sequence, reason) do
    id = "invalid_realized_feedback:#{reason}:#{sequence}"
    realized_activity_id = source_realized_activity_id(source_activity) || id
    planned_activity_id = invalid_realized_planned_activity_id(source_activity)
    timeline_id = invalid_realized_timeline_id(source_activity)
    unsupported_status = unsupported_realized_status(source_activity, reason)

    %{
      "id" => id,
      "source_activity" => source_activity,
      "realized_activity_id" => realized_activity_id,
      "planned_activity_id" => planned_activity_id,
      "timeline_id" => timeline_id,
      "status" => "invalid",
      "reason" => reason,
      "invalid_realized_feedback_input" => true,
      "invalid_realized_feedback_input_reason" => reason,
      "unsupported_realized_status" => unsupported_status,
      "realized_activity_context" =>
        %{
          "realized_activity_id" => realized_activity_id,
          "planned_activity_id" => planned_activity_id,
          "timeline_id" => timeline_id,
          "invalid_realized_feedback_input" => true,
          "invalid_realized_feedback_input_reason" => reason,
          "unsupported_realized_status" => unsupported_status,
          "source_activity" => source_activity
        }
        |> compact_map()
    }
    |> compact_map()
  end

  defp put_invalid_realized_feedback_sections(row, invalid_sections),
    do: RealizedFeedbackValidation.put_invalid_realized_feedback_sections(row, invalid_sections)

  defp source_activity_context(activity_id, activity, timeline_row, shared) do
    (Map.get(timeline_row, "activity_context") || %{})
    |> Map.merge(%{
      "activity_id" => activity_id,
      "timeline_id" => Map.get(timeline_row, "timeline_id"),
      "activity_type" => Map.get(activity, "type"),
      "scenario_id" => Map.get(activity, "scenario_id"),
      "status" => Map.get(activity, "status"),
      "approval_status" => Map.get(activity, "approval_status"),
      "direction" => Map.get(timeline_row, "direction"),
      "ground_station_id" => Map.get(timeline_row, "ground_station_id"),
      "spacecraft_id" => activity_spacecraft_id(activity),
      "target_id" => Map.get(timeline_row, "target_id"),
      "resource_id" => first_identifier(activity, ["resource_id", "resource"]),
      "target_priority" =>
        first_number(activity, ["target_priority", ["metadata", "target_priority"]]),
      "source_window_id" => Map.get(timeline_row, "source_window_id"),
      "timeline_identity" => Map.get(timeline_row, "timeline_identity"),
      "timeline_integrity_status" => Map.get(timeline_row, "timeline_integrity_status"),
      "timeline_integrity_issue_count" => Map.get(timeline_row, "timeline_integrity_issue_count"),
      "timeline_integrity_issue_types" => Map.get(timeline_row, "timeline_integrity_issue_types"),
      "timeline_integrity_issues" => Map.get(timeline_row, "timeline_integrity_issues"),
      "missing_dependency_activity_ids" =>
        Map.get(timeline_row, "missing_dependency_activity_ids"),
      "missing_dependency_timeline_ids" =>
        Map.get(timeline_row, "missing_dependency_timeline_ids"),
      "dependency_cycle_activity_ids" => Map.get(timeline_row, "dependency_cycle_activity_ids"),
      "dependency_cycle_timeline_ids" => Map.get(timeline_row, "dependency_cycle_timeline_ids"),
      "dependency_order_violation_activity_ids" =>
        Map.get(timeline_row, "dependency_order_violation_activity_ids"),
      "dependency_order_violation_timeline_ids" =>
        Map.get(timeline_row, "dependency_order_violation_timeline_ids"),
      "exclusivity_violation_activity_ids" =>
        Map.get(timeline_row, "exclusivity_violation_activity_ids"),
      "exclusivity_violation_timeline_ids" =>
        Map.get(timeline_row, "exclusivity_violation_timeline_ids"),
      "exclusivity_violation_group" => Map.get(timeline_row, "exclusivity_violation_group"),
      "maneuver_success_factor" =>
        first_unit_interval_number(activity, [
          "maneuver_success_factor",
          ["metadata", "maneuver_success_factor"]
        ]),
      "maneuver_success_factor_source" =>
        Map.get(activity, "maneuver_success_factor_source") ||
          get_in(activity, ["metadata", "maneuver_success_factor_source"])
    })
    |> Map.merge(maneuver_delta_v_context(activity))
    |> Map.merge(shared)
    |> compact_map()
  end

  defp realized_activity_context(id, planned_activity_id, timeline_id, status, activity) do
    %{
      "activity_id" => planned_activity_id || id,
      "realized_activity_id" => id,
      "planned_activity_id" => planned_activity_id,
      "timeline_id" => timeline_id,
      "activity_type" => Map.get(activity, "type"),
      "status" => status,
      "feedback_status" => activity["feedback_status"] || realized_feedback_status(activity),
      "direction" => Map.get(activity, "direction"),
      "ground_station_id" => identifier(activity, "ground_station_id"),
      "spacecraft_id" => identifier(activity, "spacecraft_id"),
      "target_id" => identifier(activity, "target_id"),
      "resource_id" => identifier(activity, "resource_id"),
      "target_priority" => first_number(activity, ["target_priority"]),
      "timeline_identity" =>
        realized_timeline_identity(id, planned_activity_id, timeline_id, activity),
      "approval_status" => activity["approval_status"],
      "locked" => realized_activity_locked(activity),
      "executed" => realized_activity_executed(activity),
      "execution_status" => activity["execution_status"],
      "source_window_id" => Map.get(activity, "source_window_id"),
      "actual_starts_at_s" => first_number(activity, ["actual_starts_at_s"]),
      "actual_ends_at_s" => first_number(activity, ["actual_ends_at_s"]),
      "actual_throughput_mb" => actual_throughput_mb(activity),
      "actual_data_rate_throughput_derivation" =>
        actual_data_rate_throughput_derivation(activity),
      "actual_data_volume_mb" => actual_data_volume_mb(activity),
      "contact_success" => Map.get(activity, "contact_success"),
      "contact_result" => provider_result_artifact_value(Map.get(activity, "contact_result")),
      "contact_success_factor" => realized_contact_success_factor(activity),
      "contact_success_factor_source" => realized_contact_success_factor_source(activity),
      "command_success" => Map.get(activity, "command_success"),
      "command_success_factor" => realized_command_success_factor(activity),
      "command_success_factor_source" => realized_command_success_factor_source(activity),
      "observation_success_factor" => realized_observation_success_factor(activity),
      "observation_success_factor_source" => realized_observation_success_factor_source(activity),
      "feedback_weight" => normalized_feedback_weight(activity),
      "feedback_weight_source" => normalized_feedback_weight_source(activity),
      "maneuver_success_factor" =>
        SuccessFactor.unit_interval_number_or_nil(activity["maneuver_success_factor"]),
      "maneuver_success_factor_source" => activity["maneuver_success_factor_source"],
      "maneuver_success" => Map.get(activity, "maneuver_success"),
      "command_result" => provider_result_artifact_value(Map.get(activity, "command_result")),
      "maneuver_result" => provider_result_artifact_value(Map.get(activity, "maneuver_result")),
      "completed_fraction" => normalized_completed_fraction(activity),
      "reason" => Map.get(activity, "reason")
    }
    |> Map.merge(LinkContext.realized(activity))
    |> Map.merge(station_calendar_context(activity))
    |> Map.merge(ExecutionUncertainty.realized_context(activity))
    |> Map.merge(operational_context(activity))
    |> Map.merge(ThermalContext.realized(activity))
    |> Map.merge(realized_product_context(activity))
    |> Map.merge(realized_provider_context(activity))
    |> compact_map()
  end

  defp realized_activity_locked(activity) do
    first_boolean(activity, [
      "locked",
      ["metadata", "locked"]
    ])
  end

  defp realized_activity_executed(activity) do
    first_boolean(activity, [
      "executed",
      ["metadata", "executed"]
    ])
  end

  defp operational_context(activity),
    do: OperationalContext.build(activity, @stable_id_validation)

  defp thermal_context(activity), do: ThermalContext.build(activity)

  defp link_context(activity), do: LinkContext.build(activity)

  defp station_calendar_context(activity) do
    StationCalendarContext.build(activity)
  end

  defp first_boolean(map, keys) do
    Enum.reduce_while(keys, nil, fn key, _value ->
      value =
        case key do
          path when is_list(path) -> get_in(map, path)
          key -> first_value(map, [key])
        end

      case boolean_value(value) do
        value when is_boolean(value) -> {:halt, value}
        nil -> {:cont, nil}
      end
    end)
  end

  defp first_string(map, keys) do
    Enum.find_value(keys, fn key ->
      case first_value(map, [key]) |> stringify_scalar() do
        value when value in [nil, ""] -> nil
        value -> value
      end
    end)
  end

  defp planned_product_context(activity) do
    %{
      "collection_id" => first_identifier(activity, ["collection_id", "collection"]),
      "product_id" => first_identifier(activity, ["product_id", "data_product_id"]),
      "product_ids" =>
        first_value(activity, ["product_ids", "data_product_ids"])
        |> normalize_id_list(["id", "product_id", "data_product_id"]),
      "payload_id" => first_identifier(activity, ["payload_id", "payload"]),
      "instrument_id" => first_identifier(activity, ["instrument_id", "instrument"]),
      "data_volume_mb" => planned_data_volume_mb(activity),
      "estimated_data_volume_mb" =>
        first_number(activity, ["estimated_data_volume_mb", "data_volume_mb"]),
      "estimated_storage_mb" =>
        first_number(activity, ["estimated_storage_mb", "data_volume_mb"]),
      "estimated_downlink_mb" => first_number(activity, ["estimated_downlink_mb"]),
      "required_downlink_mb" => first_number(activity, ["required_downlink_mb"])
    }
    |> compact_map()
  end

  defp realized_product_context(activity) do
    %{
      "collection_id" => identifier(activity, "collection_id"),
      "product_id" => identifier(activity, "product_id"),
      "product_ids" =>
        activity["product_ids"]
        |> normalize_id_list(["id", "product_id", "data_product_id"]),
      "payload_id" => identifier(activity, "payload_id"),
      "instrument_id" => identifier(activity, "instrument_id"),
      "actual_data_volume_mb" => actual_data_volume_mb(activity),
      "data_volume_mb" => actual_data_volume_mb(activity),
      "required_downlink_mb" => first_number(activity, ["required_downlink_mb"])
    }
    |> compact_map()
  end

  defp realized_provider_context(activity) do
    raw_scheduler_handoff = Map.get(activity, "scheduler_handoff")
    scheduler_handoff = if is_map(raw_scheduler_handoff), do: raw_scheduler_handoff, else: %{}

    %{
      "source" => Map.get(activity, "source"),
      "provider" => Map.get(activity, "provider"),
      "source_quality" => activity["source_quality"],
      "adapter" => Map.get(activity, "adapter"),
      "adapter_version" => Map.get(activity, "adapter_version"),
      "external_id" => identifier(activity, "external_id"),
      "schema_contract" =>
        Map.get(activity, "schema_contract") || Map.get(scheduler_handoff, "schema_contract"),
      "trust_boundary" =>
        Map.get(activity, "trust_boundary") || get_in(activity, ["provenance", "trust_boundary"]),
      "received_at" => Map.get(activity, "received_at"),
      "ingested_at" => Map.get(activity, "ingested_at"),
      "provenance" => Map.get(activity, "provenance"),
      "metadata" => Map.get(activity, "metadata"),
      "scheduler_handoff" => if(is_map(raw_scheduler_handoff), do: raw_scheduler_handoff),
      "invalid_scheduler_handoff" => if(invalid_scheduler_handoff?(activity), do: true),
      "invalid_scheduler_handoff_reason" =>
        if(invalid_scheduler_handoff?(activity), do: "scheduler_handoff_must_be_object"),
      "source_scheduler_handoff" =>
        if(invalid_scheduler_handoff?(activity),
          do: %{"invalid_import_shape" => stringify_keys(raw_scheduler_handoff)}
        )
    }
  end

  defp invalid_scheduler_handoff?(%{"scheduler_handoff" => scheduler_handoff}),
    do: not is_map(scheduler_handoff)

  defp invalid_scheduler_handoff?(_activity), do: false

  defp realized_timeline_identity(_id, _planned_activity_id, nil, _activity), do: nil

  defp realized_timeline_identity(id, planned_activity_id, timeline_id, activity) do
    %{
      "timeline_id" => timeline_id,
      "activity_id" => planned_activity_id || id,
      "activity_type" => Map.get(activity, "type"),
      "scenario_id" => Map.get(activity, "scenario_id"),
      "subject_id" =>
        identifier(activity, "ground_station_id") || identifier(activity, "target_id") ||
          identifier(activity, "spacecraft_id"),
      "source_window_id" =>
        Map.get(activity, "source_window_id") || get_in(activity, ["source_window", "id"])
    }
    |> compact_map()
  end

  defp put_realized_match_context(row, planned_id, strategy, ambiguity) do
    context =
      row
      |> Map.get("realized_activity_context", %{})
      |> Map.put("match_strategy", strategy)
      |> maybe_put(
        "matched_planned_activity_id",
        matched_planned_activity_id(planned_id, strategy)
      )
      |> maybe_put(
        "ambiguous_planned_timeline_id",
        Map.get(ambiguity || %{}, "ambiguous_planned_timeline_id")
      )
      |> maybe_put(
        "ambiguous_planned_activity_ids",
        Map.get(ambiguity || %{}, "ambiguous_planned_activity_ids")
      )

    Map.put(row, "realized_activity_context", context)
  end

  defp matched_planned_activity_id(planned_id, strategy)
       when strategy in ["planned_activity_id", "timeline_id", "activity_id"],
       do: planned_id

  defp matched_planned_activity_id(_planned_id, _strategy), do: nil

  defp planned_by_timeline_id(planned) do
    planned
    |> Enum.reject(&(Map.get(&1, "timeline_id") in [nil, ""]))
    |> Enum.group_by(& &1["timeline_id"])
    |> Map.new(fn
      {timeline_id, [row]} ->
        {timeline_id, row["id"]}

      {timeline_id, rows} ->
        {timeline_id, ambiguous_timeline_match(timeline_id, Enum.sort_by(rows, & &1["id"]))}
    end)
  end

  defp realized_match(
         %{"source_activity" => %{"manifest_id" => _, "planned_activity_id" => id}},
         planned,
         _
       ) do
    {id, if(Map.has_key?(planned, id), do: "planned_activity_id", else: "unmatched_realized"),
     nil}
  end

  defp realized_match(realized, planned_by_id, planned_by_timeline_id) do
    planned_activity_id = Map.get(realized, "planned_activity_id")
    timeline_id = Map.get(realized, "timeline_id")
    realized_id = Map.get(realized, "id")

    cond do
      is_binary(planned_activity_id) and Map.has_key?(planned_by_id, planned_activity_id) ->
        {planned_activity_id, "planned_activity_id", nil}

      is_binary(timeline_id) and Map.has_key?(planned_by_timeline_id, timeline_id) ->
        case Map.fetch!(planned_by_timeline_id, timeline_id) do
          id when is_binary(id) -> {id, "timeline_id", nil}
          ambiguity -> {realized_id, "ambiguous_timeline_id", ambiguity}
        end

      Map.has_key?(planned_by_id, realized_id) ->
        {realized_id, "activity_id", nil}

      true ->
        {realized_id, "unmatched_realized", nil}
    end
  end

  defp ambiguous_timeline_match(timeline_id, planned_rows) do
    %{
      "ambiguous_planned_timeline_id" => timeline_id,
      "ambiguous_planned_match_count" => length(planned_rows),
      "ambiguous_planned_activity_ids" => Enum.map(planned_rows, & &1["id"]),
      "ambiguous_planned_activities" => Enum.map(planned_rows, & &1["source_activity"])
    }
  end

  defp reconciliation_row(id, planned_by_id, realized_matches, timing_variance_threshold_s) do
    planned = Map.get(planned_by_id, id)
    realized = List.first(realized_matches)
    feedback_kind = feedback_kind(planned, realized)

    execution_uncertainty_context =
      execution_uncertainty_reconciliation_context(planned, realized)

    match_strategy = value(realized, "match_strategy") || "unmatched_planned"

    %{
      "activity_id" => id,
      "match_strategy" => match_strategy,
      "ambiguous_planned_timeline_id" => value(realized, "ambiguous_planned_timeline_id"),
      "ambiguous_planned_match_count" => value(realized, "ambiguous_planned_match_count"),
      "ambiguous_planned_activity_ids" => value(realized, "ambiguous_planned_activity_ids"),
      "ambiguous_planned_activities" => value(realized, "ambiguous_planned_activities"),
      "feedback_kind" => feedback_kind,
      "planned_timeline_id" => value(planned, "timeline_id"),
      "timeline_identity" => value(planned, "timeline_identity")
    }
    |> Map.merge(ReconciliationCommunicationsEvidence.context(planned, realized))
    |> Map.merge(ReconciliationIdentity.context(planned, realized))
    |> Map.merge(ReconciliationLifecycleEvidence.context(planned, realized))
    |> Map.merge(ReconciliationObservationEvidence.context(planned, realized))
    |> Map.merge(
      ReconciliationOutcomeEvidence.context(
        realized,
        feedback_kind,
        @provider_result_map_value_keys,
        @realized_failure_statuses
      )
    )
    |> Map.merge(ReconciliationPlanEvidence.context(planned))
    |> Map.merge(ReconciliationRealizedIngressEvidence.context(realized))
    |> Map.merge(ReconciliationResourceEvidence.context(planned, realized))
    |> Map.merge(ReconciliationStationCalendarEvidence.context(planned, realized))
    |> Map.merge(
      ReconciliationTimingEvidence.context(planned, realized, timing_variance_threshold_s)
    )
    |> Map.merge(ExecutionUncertainty.maneuver_reconciliation_context(planned, realized))
    |> Map.merge(SuccessFactor.reconciliation_context(planned, realized))
    |> Map.merge(Throughput.reconciliation_context(planned, realized))
    |> Map.merge(execution_uncertainty_context)
    |> put_duplicate_realized_feedback(realized_matches)
    |> ReconciliationIdentity.put_mismatch_summary()
    |> put_operational_feedback_exclusion()
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp put_operational_feedback_exclusion(row), do: OperationalFeedbackExclusion.apply(row)

  defp put_duplicate_realized_feedback(row, realized_matches) when length(realized_matches) > 1 do
    row
    |> Map.put("realized_match_count", length(realized_matches))
    |> Map.put("realized_activity_ids", Enum.map(realized_matches, & &1["realized_activity_id"]))
    |> Map.put("realized_statuses", Enum.map(realized_matches, & &1["status"]))
    |> Map.put("realized_match_strategies", Enum.map(realized_matches, & &1["match_strategy"]))
    |> Map.put("realized_activities", Enum.map(realized_matches, & &1["source_activity"]))
  end

  defp put_duplicate_realized_feedback(row, _realized_matches), do: row

  defp stable_scalar_identifier(value), do: FeedbackAggregation.stable_identifier(value)

  defp value(nil, _key), do: nil
  defp value(map, key), do: Map.get(map, key)

  defp source_activity_value(%{} = source_activity, primary_key, fallback_key) do
    Map.get(source_activity, primary_key) || Map.get(source_activity, fallback_key)
  end

  defp source_activity_value(_source_activity, _primary_key, _fallback_key), do: nil

  defp feedback_kind(planned, realized) do
    value(planned, "operational_kind") ||
      realized_operational_kind(realized) ||
      "activity"
  end

  defp realized_operational_kind(nil), do: nil
  defp realized_operational_kind(%{"type" => "command"}), do: "command"
  defp realized_operational_kind(%{"type" => "health_check"}), do: "health_check"
  defp realized_operational_kind(%{"type" => "observe"}), do: "observation"
  defp realized_operational_kind(%{"type" => "impulsive_burn"}), do: "maneuver"
  defp realized_operational_kind(%{"type" => "slew"}), do: "attitude"
  defp realized_operational_kind(%{"type" => "coast"}), do: "coast"

  defp realized_operational_kind(%{"direction" => direction})
       when direction in @command_contact_directions,
       do: "command"

  defp realized_operational_kind(%{"direction" => "health_check"}), do: "health_check"

  defp realized_operational_kind(%{"type" => type})
       when type in ["downlink", "planned_contact", "tracking"],
       do: "contact"

  defp realized_operational_kind(%{"direction" => direction})
       when direction in ["downlink", "tracking"],
       do: "contact"

  defp realized_operational_kind(%{"ground_station_id" => ground_station_id})
       when is_binary(ground_station_id) and ground_station_id != "",
       do: "contact"

  defp realized_operational_kind(%{"station_id" => station_id})
       when is_binary(station_id) and station_id != "",
       do: "contact"

  defp realized_operational_kind(_activity), do: nil

  defp activity_spacecraft_id(activity) do
    [
      Map.get(activity, "spacecraft_id"),
      Map.get(activity, "satellite_id"),
      nested_identity(activity, ["spacecraft", "satellite"], [
        "spacecraft_id",
        "satellite_id",
        "id"
      ])
    ]
    |> Enum.find_value(&stable_scalar_identifier/1)
  end

  defp nested_identity(activity, object_keys, identity_keys) do
    Enum.find_value(object_keys, fn object_key ->
      case Map.get(activity, object_key) do
        %{} = object ->
          Enum.find_value(identity_keys, fn identity_key ->
            identifier(object, identity_key)
          end)

        _value ->
          nil
      end
    end)
  end

  defp provider_result_artifact_value(result),
    do: ProviderResult.artifact_value(result, @provider_result_map_value_keys)

  defp identifier(map, key), do: RealizedIdentity.identifier(map, key, @stable_id_validation)

  defp realized_input_identity_issue(activity),
    do: RealizedIdentity.input_issue(activity, @stable_id_validation)

  defp realized_status_supported?(activity),
    do: RealizedStatus.supported?(activity, @realized_status_policy)

  defp realized_status(activity),
    do: RealizedStatus.value(activity, @realized_status_policy)

  defp realized_feedback_status(activity),
    do: RealizedStatus.feedback_value(activity, @realized_status_policy)

  defp source_realized_activity_id(source_activity),
    do: RealizedIdentity.source_id(source_activity, @stable_id_validation)

  defp invalid_realized_planned_activity_id(source_activity),
    do: RealizedIdentity.invalid_planned_id(source_activity, @stable_id_validation)

  defp invalid_realized_timeline_id(source_activity),
    do: RealizedIdentity.invalid_timeline_id(source_activity, @stable_id_validation)

  defp invalid_realized_status_reason(activity) do
    RealizedStatus.invalid_reason(activity, @realized_status_policy)
  end

  defp unsupported_realized_status(source_activity, reason),
    do: RealizedStatus.unsupported_value(source_activity, reason, @realized_status_policy)

  defp realized_id!(activity), do: RealizedIdentity.id!(activity, @stable_id_validation)

  defp first_number(map, keys), do: Throughput.first_number(map, keys)
  defp planned_data_volume_mb(activity), do: Throughput.planned_data_volume_mb(activity)
  defp actual_data_volume_mb(activity), do: Throughput.actual_data_volume_mb(activity)
  defp actual_throughput_mb(activity), do: Throughput.actual_throughput_mb(activity)

  defp actual_data_rate_throughput_derivation(activity),
    do: Throughput.actual_data_rate_throughput_derivation(activity)

  defp normalized_feedback_weight(activity) do
    case first_number(activity, [
           "feedback_weight",
           "feedback_sample_weight",
           "sample_weight",
           "confidence_weight"
         ]) do
      value when is_number(value) and value >= 0.0 -> value * 1.0
      _value -> nil
    end
  end

  defp normalized_feedback_weight_source(activity) do
    first_string(activity, [
      "feedback_weight_source",
      "feedback_sample_weight_source",
      "sample_weight_source",
      "confidence_weight_source"
    ])
  end

  defp maneuver_delta_v_context(activity) do
    ExecutionUncertainty.maneuver_delta_v_context(activity)
  end

  defp activity_execution_uncertainty_context(activity) do
    ExecutionUncertainty.activity_context(activity)
  end

  defp execution_uncertainty_reconciliation_context(planned, realized) do
    ExecutionUncertainty.reconciliation_context(planned, realized)
  end

  defp maneuver_delta_v(activity) do
    ExecutionUncertainty.maneuver_delta_v(activity)
  end

  defp vector_norm(value), do: ExecutionUncertainty.vector_norm(value)

  defp realized_observation_success_factor(activity) do
    SuccessFactor.observation(activity, @provider_result_map_value_keys)
  end

  defp realized_observation_success_factor_source(activity) do
    SuccessFactor.observation_source(activity, @provider_result_map_value_keys)
  end

  defp normalized_completed_fraction(activity) do
    unit_interval_number_or_nil(Map.get(activity, "completed_fraction"))
  end

  defp first_unit_interval_number(activity, fields),
    do: SuccessFactor.first_unit_interval_number(activity, fields)

  defp realized_contact_success_factor(activity) do
    SuccessFactor.contact(activity, @command_contact_directions)
  end

  defp realized_contact_success_factor_source(activity) do
    SuccessFactor.contact_source(activity, @command_contact_directions)
  end

  defp realized_command_success_factor(activity) do
    SuccessFactor.command(activity, @command_contact_directions)
  end

  defp realized_command_success_factor_source(activity) do
    SuccessFactor.command_source(activity, @command_contact_directions)
  end

  defp unit_interval_number_or_nil(value),
    do: SuccessFactor.unit_interval_number_or_nil(value)

  defp first_identifier(map, keys),
    do: RealizedIdentity.first_identifier(map, keys, @stable_id_validation)

  defp first_value(map, keys), do: RealizedIdentity.first_value(map, keys)

  defp normalize_id_list(value, map_keys),
    do: RealizedIdentity.normalize_list(value, map_keys, @stable_id_validation)

  defp required_id!(map, key), do: RealizedIdentity.required_id!(map, key)

  defp stringify_keys(value), do: ArtifactValue.stringify_keys(value)
  defp stringify_scalar(value), do: ArtifactValue.stringify_scalar(value)
  defp boolean_value(value), do: ArtifactValue.boolean_value(value)
  defp compact_map(map), do: ArtifactValue.compact_map(map)
  defp maybe_put(map, key, value), do: ArtifactValue.maybe_put(map, key, value)
end
