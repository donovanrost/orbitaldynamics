defmodule OrbitalDynamics.CampaignEvidence.Families.Provenance do
  @moduledoc """
  The provenance stage's registry: for each family, the provenance projection of its source
  report summary (the header, copied fields and pressure flags a later stage can read from the
  summary alone) and the prefixed fields it contributes to the source report summary. The
  declarations live in `Families.<Family>.Provenance.declaration/0`; the engine is
  `Orbital.Lineage.Provenance`.

  A declaration is `%{key: summary key, name: token, replay: ..., projection: ...}`:

    * `replay` is the engine's replay declaration (`Orbital.Lineage.Provenance`) without
      `assumptions`/`model`: `model` defaults to `artifact_only_candidate_refresh_<name>_replay_summary`
      and the assumptions are the common template (execution boundary, operator authority, scheduler
      write, candidate generation) plus `assumptions: [...]` of the declaration: `:import_approval`
      adds the import approval entry, a string adds `"<string>" => "not_performed_by_summary"` and
      `{key, value}` adds a pair.
    * `input_fun: fn refresh -> {summary, source, scope} end` selects the summary to replay itself.
    * `plain_name` names the scope of a summary read from the source reports when it differs
      from `name`.
    * `branch_source_key` names the `source` of a summary read from the candidate source when it
      differs from `key` (BUG-D2c-1).
    * `projection` is the engine's projection declaration; with `branch: true` its flags are read
      from the candidate source's own summary when the refresh carries one.
    * `also: fn source_reports -> map end` adds fields that are not a projection of the summary.

  A family that does not follow the one-summary shape names its own `replay_fun: fn refresh -> map`
  and/or `fields_fun: fn refresh, source_reports -> map`.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding
  alias Orbital.Lineage.Provenance

  @families %{
    candidate_diff: OrbitalDynamics.CampaignEvidence.Families.CandidateDiff.Provenance,
    candidate_rejection: OrbitalDynamics.CampaignEvidence.Families.CandidateRejection.Provenance,
    command_window: OrbitalDynamics.CampaignEvidence.Families.CommandWindow.Provenance,
    constraint: OrbitalDynamics.CampaignEvidence.Families.Constraint.Provenance,
    contact_allocation: OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Provenance,
    contact_contention: OrbitalDynamics.CampaignEvidence.Families.ContactContention.Provenance,
    contact_contention_resolution:
      OrbitalDynamics.CampaignEvidence.Families.ContactContentionResolution.Provenance,
    contact_filter: OrbitalDynamics.CampaignEvidence.Families.ContactFilter.Provenance,
    contact_intent: OrbitalDynamics.CampaignEvidence.Families.ContactIntent.Provenance,
    freshness: OrbitalDynamics.CampaignEvidence.Families.Freshness.Provenance,
    link_capacity: OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Provenance,
    maneuver_review: OrbitalDynamics.CampaignEvidence.Families.ManeuverReview.Provenance,
    model_acceptance: OrbitalDynamics.CampaignEvidence.Families.ModelAcceptance.Provenance,
    objective_gap: OrbitalDynamics.CampaignEvidence.Families.ObjectiveGap.Provenance,
    operational_readiness:
      OrbitalDynamics.CampaignEvidence.Families.OperationalReadiness.Provenance,
    operational_timeline:
      OrbitalDynamics.CampaignEvidence.Families.OperationalTimeline.Provenance,
    provider_counteroffer:
      OrbitalDynamics.CampaignEvidence.Families.ProviderCounteroffer.Provenance,
    quality_gate: OrbitalDynamics.CampaignEvidence.Families.QualityGate.Provenance,
    refresh_budget: OrbitalDynamics.CampaignEvidence.Families.RefreshBudget.Provenance,
    resource_filter: OrbitalDynamics.CampaignEvidence.Families.ResourceFilter.Provenance,
    resource_projection: OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.Provenance,
    schema_validation: OrbitalDynamics.CampaignEvidence.Families.SchemaValidation.Provenance,
    station_calendar: OrbitalDynamics.CampaignEvidence.Families.StationCalendar.Provenance,
    station_reservation: OrbitalDynamics.CampaignEvidence.Families.StationReservation.Provenance,
    storage_downlink_pressure:
      OrbitalDynamics.CampaignEvidence.Families.StorageDownlinkPressure.Provenance,
    timeline_activity_approval_state:
      OrbitalDynamics.CampaignEvidence.Families.TimelineActivityApprovalState.Provenance,
    timeline_activity_lifecycle_state:
      OrbitalDynamics.CampaignEvidence.Families.TimelineActivityLifecycleState.Provenance,
    timeline_activity_precondition:
      OrbitalDynamics.CampaignEvidence.Families.TimelineActivityPrecondition.Provenance,
    timeline_activity_state:
      OrbitalDynamics.CampaignEvidence.Families.TimelineActivityState.Provenance,
    timeline_activity_status_state:
      OrbitalDynamics.CampaignEvidence.Families.TimelineActivityStatusState.Provenance,
    timeline_dependency_impact:
      OrbitalDynamics.CampaignEvidence.Families.TimelineDependencyImpact.Provenance,
    timeline_diff: OrbitalDynamics.CampaignEvidence.Families.TimelineDiff.Provenance,
    timeline_feedback: OrbitalDynamics.CampaignEvidence.Families.TimelineFeedback.Provenance,
    timeline_integrity: OrbitalDynamics.CampaignEvidence.Families.TimelineIntegrity.Provenance,
    timeline_lifecycle_state:
      OrbitalDynamics.CampaignEvidence.Families.TimelineLifecycleState.Provenance,
    timeline_publication:
      OrbitalDynamics.CampaignEvidence.Families.TimelinePublication.Provenance,
    timeline_transition_application:
      OrbitalDynamics.CampaignEvidence.Families.TimelineTransitionApplication.Provenance,
    validation_safety_case:
      OrbitalDynamics.CampaignEvidence.Families.ValidationSafetyCase.Provenance
  }

  @doc "The provenance projection of `family` for a candidate refresh or a refresh artifact."
  def replay(family, refresh_or_artifact) do
    declaration = declaration(family)

    case declaration do
      %{replay_fun: replay_fun} ->
        replay_fun.(refresh_or_artifact)

      _declaration ->
        {summary, source, scope} = replay_input(declaration, refresh_or_artifact)
        summary(family, summary, source, scope)
    end
  end

  @doc """
  The family summary to replay, its source and its scope: the candidate source's own summary
  when the refresh carries one, otherwise the family summary of the refresh's source reports.
  """
  def replay_input(family, refresh_or_artifact) when is_atom(family),
    do: family |> declaration() |> replay_input(refresh_or_artifact)

  def replay_input(%{input_fun: input_fun}, refresh_or_artifact),
    do: input_fun.(refresh_or_artifact)

  def replay_input(%{key: key, name: name} = declaration, refresh_or_artifact) do
    case branch_summary(refresh_or_artifact, key) do
      nil ->
        {refresh_or_artifact |> source_reports() |> Map.get(key, %{}),
         "candidate_refresh.source_report_provenance." <> key,
         "#{Map.get(declaration, :plain_name, name)}_source_report_provenance_only"}

      branch ->
        {branch,
         "candidate_refresh.candidate_source.candidate_refresh_request_source_report_summary." <>
           Map.get(declaration, :branch_source_key, key),
         "#{name}_candidate_source_report_summary_only"}
    end
  end

  @doc "The provenance projection of a family summary read from `source` in `scope`."
  def summary(family, family_summary, source, scope) do
    %{name: name, replay: replay} = declaration(family)

    Provenance.summary(
      replay
      |> Map.put_new(:model, "artifact_only_candidate_refresh_#{name}_replay_summary")
      |> Map.put(:assumptions, assumptions(name, Map.get(replay, :assumptions, []))),
      family_summary,
      source,
      scope
    )
  end

  @doc "The source reports (`%{summary key => summary}`) of a refresh."
  def source_reports(refresh_or_artifact) when is_map(refresh_or_artifact) do
    refresh_or_artifact
    |> ValueEncoding.stringify_keys()
    |> SourceReportSummary.source_reports(&Summary.input_provenance/1)
  end

  def source_reports(_refresh_or_artifact), do: source_reports(%{})

  @doc "The family summary the candidate source of a refresh carries, or `nil`."
  def branch_summary(refresh_or_artifact, key),
    do: SourceReportSummary.branch_family(refresh_or_artifact, key, &Summary.input_provenance/1)

  @doc "The prefixed fields every declared family contributes to the source report summary."
  def source_report_fields(refresh_or_artifact, source_reports) do
    Enum.reduce(Map.keys(@families), %{}, fn family, fields ->
      Map.merge(fields, source_report_fields(family, refresh_or_artifact, source_reports))
    end)
  end

  @doc "The prefixed fields `family` contributes to the source report summary."
  def source_report_fields(family, refresh_or_artifact, source_reports) do
    declaration = declaration(family)

    case declaration do
      %{fields_fun: fields_fun} ->
        fields_fun.(refresh_or_artifact, source_reports)

      %{key: key, projection: projection} ->
        flags = flag_summary(declaration, refresh_or_artifact, source_reports)

        projection
        |> Provenance.projection(source_reports, key, summary(family, flags, "", ""))
        |> Map.merge(also(declaration, source_reports))
    end
  end

  # The summary the pressure flags are computed from.
  defp flag_summary(%{key: key} = declaration, refresh_or_artifact, source_reports) do
    branch = if declaration.projection[:branch], do: branch_summary(refresh_or_artifact, key)

    branch || Map.get(source_reports, key, %{})
  end

  defp also(%{also: also}, source_reports), do: also.(source_reports)
  defp also(_declaration, _source_reports), do: %{}

  # What a provenance projection does not do: the same for every family, plus the family's own.
  defp assumptions(name, extra) do
    Enum.reduce(extra, base_assumptions(name), fn
      :import_approval, acc ->
        Map.put(acc, "import_approval", "not_granted_by_#{name}_replay_summary")

      {key, value}, acc ->
        Map.put(acc, key, value)

      key, acc when is_binary(key) ->
        Map.put(acc, key, "not_performed_by_summary")
    end)
  end

  defp base_assumptions(name) do
    %{
      "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
      "operator_authority" => "not_granted_by_#{name}_replay_summary",
      "scheduler_write" => "not_performed_by_summary",
      "candidate_generation" => "not_performed_by_summary"
    }
  end

  defp declaration(%{} = declaration), do: declaration
  defp declaration(family), do: @families |> Map.fetch!(family) |> then(& &1.declaration())
end
