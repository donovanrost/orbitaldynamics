defmodule OrbitalDynamics.CampaignPlanner.TimelineSourceReports do
  @moduledoc false

  # Timeline reports and summaries of a mission state or prior plan, by
  # kind (see `kind/1`): the source then canonical key's reports, then the
  # result artifacts' (embedded reports, or for kinds with a contract each
  # artifact that is one itself). Mission state keys are read with
  # top-level keys converted by to_string/1; prior plans and all result
  # artifacts are read as given (a nil one raises, atom keys are not found).
  # Lifecycle state summaries carry their own trust boundary at the top
  # level.

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  # {keys, result artifact step, options}: `:embedded` or a contract;
  # options `inherit_self:`, `lifecycle_trust_boundary:` (transform),
  # `path_suffix:` and `prior_plan_direct: :maps` (single maps only).
  defp kind(:diff),
    do:
      {["source_timeline_diff_report", "timeline_diff_report"], :embedded,
       prior_plan_direct: :maps}

  defp kind(:integrity),
    do:
      {["source_timeline_integrity_report", "timeline_integrity_report"],
       "timeline_integrity_report.v1", []}

  defp kind(:dependency_impact),
    do:
      {["source_timeline_dependency_impact_summary", "timeline_dependency_impact_summary"],
       "timeline_dependency_impact_summary.v1", []}

  defp kind(:publication),
    do:
      {["source_timeline_publication_summary", "timeline_publication_summary"],
       "timeline_publication_summary.v1", []}

  defp kind(:lifecycle_state),
    do:
      {["source_timeline_lifecycle_state_summary", "timeline_lifecycle_state_summary"],
       "timeline_lifecycle_state_summary.v1", lifecycle_trust_boundary: true}

  defp kind(:activity_lifecycle_state),
    do:
      {["source_timeline_activity_lifecycle_state", "timeline_activity_lifecycle_state"],
       "timeline_activity_lifecycle_state.v1", inherit_self: true}

  defp kind(:activity_precondition),
    do:
      {[
         "source_timeline_activity_precondition_summary",
         "timeline_activity_precondition_summary"
       ], "timeline_activity_precondition_summary.v1", inherit_self: true}

  defp kind(:preservation_report),
    do:
      {["source_timeline_preservation_report", "timeline_preservation_report"],
       "timeline_preservation_report.v1", inherit_self: true}

  defp kind(:preservation_status),
    do:
      {["source_timeline_preservation_status", "timeline_preservation_status"],
       "timeline_preservation_status.v1", inherit_self: true}

  defp kind(:transition_application),
    do:
      {[
         "source_timeline_transition_application_report",
         "timeline_transition_application_report"
       ], :embedded, path_suffix: ".applications", prior_plan_direct: :maps}

  def mission_state_timeline_diff_reports(mission_state),
    do: mission_state_reports(mission_state, :diff)

  def mission_state_timeline_integrity_reports(mission_state),
    do: mission_state_reports(mission_state, :integrity)

  def mission_state_timeline_dependency_impact_summaries(mission_state),
    do: mission_state_reports(mission_state, :dependency_impact)

  def mission_state_timeline_publication_summaries(mission_state),
    do: mission_state_reports(mission_state, :publication)

  def mission_state_timeline_lifecycle_state_summaries(mission_state),
    do: mission_state_reports(mission_state, :lifecycle_state)

  def mission_state_timeline_activity_lifecycle_states(mission_state),
    do: mission_state_reports(mission_state, :activity_lifecycle_state)

  def mission_state_timeline_activity_precondition_summaries(mission_state),
    do: mission_state_reports(mission_state, :activity_precondition)

  def mission_state_timeline_preservation_reports(mission_state),
    do: mission_state_reports(mission_state, :preservation_report)

  def mission_state_timeline_preservation_statuses(mission_state),
    do: mission_state_reports(mission_state, :preservation_status)

  def mission_state_timeline_transition_application_reports(mission_state),
    do: mission_state_reports(mission_state, :transition_application)

  def prior_plan_timeline_diff_reports(prior_plan), do: prior_plan_reports(prior_plan, :diff)

  def prior_plan_timeline_integrity_reports(prior_plan),
    do: prior_plan_reports(prior_plan, :integrity)

  def prior_plan_timeline_dependency_impact_summaries(prior_plan),
    do: prior_plan_reports(prior_plan, :dependency_impact)

  def prior_plan_timeline_publication_summaries(prior_plan),
    do: prior_plan_reports(prior_plan, :publication)

  def prior_plan_timeline_lifecycle_state_summaries(prior_plan),
    do: prior_plan_reports(prior_plan, :lifecycle_state)

  def prior_plan_timeline_activity_lifecycle_states(prior_plan),
    do: prior_plan_reports(prior_plan, :activity_lifecycle_state)

  def prior_plan_timeline_activity_precondition_summaries(prior_plan),
    do: prior_plan_reports(prior_plan, :activity_precondition)

  def prior_plan_timeline_preservation_reports(prior_plan),
    do: prior_plan_reports(prior_plan, :preservation_report)

  def prior_plan_timeline_preservation_statuses(prior_plan),
    do: prior_plan_reports(prior_plan, :preservation_status)

  def prior_plan_timeline_transition_application_reports(prior_plan),
    do: prior_plan_reports(prior_plan, :transition_application)

  # Mission state keys given to candidate refresh, by kind (or `nil`: read
  # as they are).
  @candidate_refresh_inputs [
    diff: "source_timeline_diff_report",
    diff: "timeline_diff_report",
    nil: "source_timeline_diff_summary",
    nil: "timeline_diff_summary",
    lifecycle_state: "source_timeline_lifecycle_state_summary",
    lifecycle_state: "timeline_lifecycle_state_summary",
    integrity: "source_timeline_integrity_report",
    integrity: "timeline_integrity_report",
    dependency_impact: "source_timeline_dependency_impact_summary",
    dependency_impact: "timeline_dependency_impact_summary",
    activity_precondition: "source_timeline_activity_precondition_summary",
    activity_precondition: "timeline_activity_precondition_summary",
    preservation_report: "source_timeline_preservation_report",
    preservation_report: "timeline_preservation_report",
    preservation_status: "source_timeline_preservation_status",
    preservation_status: "timeline_preservation_status",
    publication: "source_timeline_publication_summary",
    publication: "timeline_publication_summary",
    nil: "source_timeline_transition_application_summary",
    nil: "timeline_transition_application_summary",
    nil: "source_timeline_activity_state",
    nil: "timeline_activity_state",
    nil: "source_timeline_activity_status_state",
    nil: "timeline_activity_status_state",
    nil: "source_timeline_activity_approval_state",
    nil: "timeline_activity_approval_state",
    activity_lifecycle_state: "source_timeline_activity_lifecycle_state",
    activity_lifecycle_state: "timeline_activity_lifecycle_state",
    transition_application: "source_timeline_transition_application_report",
    transition_application: "timeline_transition_application_report"
  ]

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for {kind, key} <- @candidate_refresh_inputs do
        options = if kind, do: elem(kind(kind), 2), else: []
        {key, &mission_state_direct(&1, key, options)}
      end
    )
  end

  defdelegate pressure_entries(entries), to: PressureRows
  defdelegate timeline_preservation_report_pressure_rows(reports), to: PressureRows
  defdelegate timeline_preservation_status_pressure_rows(statuses), to: PressureRows
  defdelegate timeline_transition_application_pressure_row(row), to: PressureRows

  defdelegate timeline_diff_pressure_rows(diff_reports, transition_application_reports),
    to: PressureRows

  defdelegate timeline_integrity_pressure_rows(reports), to: PressureRows
  defdelegate timeline_dependency_impact_pressure_rows(summaries), to: PressureRows

  ## Collection

  defp mission_state_reports(mission_state, kind) do
    {keys, _artifacts, options} = kind(kind)

    Enum.flat_map(keys, &mission_state_direct(mission_state, &1, options)) ++
      result_artifact_reports(mission_state, "mission_state", kind)
  end

  defp mission_state_direct(mission_state, key, options) do
    path = "mission_state.#{key}#{Keyword.get(options, :path_suffix, "")}"

    mission_state
    |> Kernel.||(%{})
    |> Collection.top_level_string_keys()
    |> Collection.direct("mission_state", [{key, path}])
    |> transform(options)
  end

  defp prior_plan_reports(prior_plan, kind) do
    {keys, _artifacts, options} = kind(kind)
    fields = Enum.map(keys, &{&1, "prior_plan.#{&1}#{Keyword.get(options, :path_suffix, "")}"})

    direct =
      case Keyword.get(options, :prior_plan_direct) do
        :maps -> Collection.direct_maps(prior_plan, "prior_plan", fields)
        nil -> Collection.direct(prior_plan, "prior_plan", fields)
      end

    transform(direct, options) ++ result_artifact_reports(prior_plan, "prior_plan", kind)
  end

  defp result_artifact_reports(container, prefix, kind) do
    case kind(kind) do
      {keys, :embedded, options} ->
        Collection.embedded(container, prefix, keys, Keyword.get(options, :path_suffix, ""))

      {keys, contract, options} ->
        Collection.typed_or_embedded(container, prefix, contract, keys,
          inherit_self: Keyword.get(options, :inherit_self, false),
          transform: transformer(options)
        )
    end
  end

  defp transform(entries, options) do
    transformer = transformer(options)
    Enum.map(entries, fn {report, path} -> {transformer.(report), path} end)
  end

  defp transformer(options) do
    if Keyword.get(options, :lifecycle_trust_boundary, false),
      do: &put_lifecycle_trust_boundary/1,
      else: & &1
  end

  # A lifecycle state summary's own, provenance or metadata trust boundary,
  # at the top level.
  defp put_lifecycle_trust_boundary(summary) do
    trust_boundary =
      Map.get(summary, "trust_boundary") ||
        get_in(summary, ["provenance", "trust_boundary"]) ||
        get_in(summary, ["metadata", "trust_boundary"])

    if trust_boundary in [nil, ""],
      do: summary,
      else: Map.put(summary, "trust_boundary", trust_boundary)
  end
end
