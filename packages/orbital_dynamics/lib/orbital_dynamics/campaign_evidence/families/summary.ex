defmodule OrbitalDynamics.CampaignEvidence.Families.Summary do
  @moduledoc """
  The summary stage's registry: the summary of the reports every family collected for a
  candidate refresh. Declarations live in `Families.<Family>.Summary.declaration/0` (with the
  readers they name); the engine is `Orbital.Lineage.Summary`.

  `input_provenance/1` is the source report summary of a whole refresh: `%{key => summary}`
  with one entry per family that collected reports. `deduplicated` families drop the reports a
  result artifact repeats from a direct mission state report before they are summarized.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary, as: Legacy
  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Summary

  # family => {summary key, mode, declaration module | legacy summarizer}
  @families %{
    candidate_diff:
      {"candidate_diff_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.CandidateDiff.Summary},
    candidate_rejection:
      {"candidate_rejection_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.CandidateRejection.Summary},
    command_window:
      {"command_window_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.CommandWindow.Summary},
    constraint:
      {"constraint_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.Constraint.Summary},
    contact_allocation:
      {"contact_allocation_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Summary},
    contact_contention:
      {"contact_contention_report", :deduplicated,
       &Legacy.ContactContention.report_input_summary/1},
    contact_contention_resolution:
      {"contact_contention_resolution_report", :deduplicated,
       &Legacy.ContactContentionResolution.report_input_summary/1},
    contact_filter:
      {"contact_filter_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.ContactFilter.Summary},
    contact_intent: {"contact_intent", :plain, &Legacy.ContactIntent.report_input_summary/1},
    freshness:
      {"freshness_report", :plain, OrbitalDynamics.CampaignEvidence.Families.Freshness.Summary},
    link_capacity:
      {"link_capacity_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Summary},
    maneuver_review:
      {"maneuver_review_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.ManeuverReview.Summary},
    model_acceptance:
      {"model_acceptance_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.ModelAcceptance.Summary},
    objective_satisfaction:
      {"objective_satisfaction_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.ObjectiveSatisfaction.Summary},
    objective_tradeoff:
      {"objective_tradeoff_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.ObjectiveTradeoff.Summary},
    operational_readiness:
      {"operational_readiness_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.OperationalReadiness.Summary},
    operational_timeline:
      {"operational_timeline_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.OperationalTimeline.Summary},
    provider_counteroffer:
      {"provider_counteroffer_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.ProviderCounteroffer.Summary},
    quality_gate:
      {"quality_gate_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.QualityGate.Summary},
    refresh_budget:
      {"refresh_budget_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.RefreshBudget.Summary},
    resource_filter:
      {"resource_filter_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.ResourceFilter.Summary},
    resource_projection:
      {"resource_projection_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.Summary},
    schema_validation:
      {"schema_validation_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.SchemaValidation.Summary},
    score_term:
      {"score_term_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.ScoreTerm.Summary},
    station_calendar:
      {"station_calendar_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.StationCalendar.Summary},
    station_reservation:
      {"station_reservation_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.StationReservation.Summary},
    timeline_activity_lifecycle_state:
      {"timeline_activity_lifecycle_state", :plain,
       OrbitalDynamics.CampaignEvidence.Families.TimelineActivityLifecycleState.Summary},
    timeline_activity_precondition:
      {"timeline_activity_precondition_summary", :plain,
       OrbitalDynamics.CampaignEvidence.Families.TimelineActivityPrecondition.Summary},
    timeline_activity_state:
      {"timeline_activity_state", :plain,
       OrbitalDynamics.CampaignEvidence.Families.TimelineActivityState.Summary},
    timeline_dependency_impact:
      {"timeline_dependency_impact_summary", :plain,
       OrbitalDynamics.CampaignEvidence.Families.TimelineDependencyImpact.Summary},
    timeline_diff:
      {"timeline_diff_report", :deduplicated,
       OrbitalDynamics.CampaignEvidence.Families.TimelineDiff.Summary},
    timeline_feedback:
      {"timeline_feedback_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.TimelineFeedback.Summary},
    timeline_integrity:
      {"timeline_integrity_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.TimelineIntegrity.Summary},
    timeline_lifecycle_state:
      {"timeline_lifecycle_state_summary", :plain,
       OrbitalDynamics.CampaignEvidence.Families.TimelineLifecycleState.Summary},
    timeline_publication:
      {"timeline_publication_summary", :plain,
       OrbitalDynamics.CampaignEvidence.Families.TimelinePublication.Summary},
    timeline_transition_application:
      {"timeline_transition_application_report", :plain,
       OrbitalDynamics.CampaignEvidence.Families.TimelineTransitionApplication.Summary},
    validation_safety_case:
      {"validation_safety_case_summary", :plain,
       OrbitalDynamics.CampaignEvidence.Families.ValidationSafetyCase.Summary}
  }

  @doc """
  The source report summary of a candidate refresh: `%{key => summary}` of the families that
  collected reports, `nil` when none did.
  """
  @spec input_provenance(map()) :: map() | nil
  def input_provenance(refresh) do
    @families
    |> Map.new(fn {family, {key, mode, _summarizer}} ->
      {key, report_input_summary(family, collect(family, refresh, mode))}
    end)
    |> Enum.reject(fn {_key, summary} -> summary in [nil, %{}] end)
    |> case do
      [] -> nil
      entries -> Map.new(entries)
    end
  end

  @doc "The summary of the collected `sources` (`[{path, report}]`) of `family`, `nil` without any."
  @spec report_input_summary(atom(), [{String.t(), map()}]) :: map() | nil
  def report_input_summary(family, sources) do
    case @families |> Map.fetch!(family) |> elem(2) do
      summarizer when is_function(summarizer, 1) -> summarizer.(sources)
      module -> Summary.build(sources, module.declaration())
    end
  end

  defp collect(family, refresh, :plain), do: Collect.refresh_reports(family, refresh)

  defp collect(family, refresh, :deduplicated),
    do: family |> Collect.refresh_reports(refresh) |> deduplicate()

  # A result artifact repeats the mission state reports it was built from. A repeated report
  # that carries a branch-local trust boundary is dropped when a direct mission state report
  # with the same content (boundary fields aside) exists.
  defp deduplicate(sources) do
    direct =
      for {path, report} <- sources,
          direct_path?(path),
          branch_local?(report),
          into: MapSet.new(),
          do: fingerprint(report)

    Enum.reject(sources, fn {path, report} ->
      repeated_path?(path) and branch_local?(report) and
        MapSet.member?(direct, fingerprint(report))
    end)
  end

  @boundary_fields ~w(trust_boundary trust_boundaries provenance metadata _source_report_trust_boundary)

  defp fingerprint(%{} = report), do: report |> Encoding.encode_value() |> drop_boundaries()
  defp fingerprint(report), do: report

  defp drop_boundaries(%{} = value),
    do: value |> Map.drop(@boundary_fields) |> Map.new(fn {k, v} -> {k, drop_boundaries(v)} end)

  defp drop_boundaries(values) when is_list(values), do: Enum.map(values, &drop_boundaries/1)
  defp drop_boundaries(value), do: value

  defp branch_local?(%{} = report) do
    report = Encoding.encode_value(report)

    report["schema_contract"] in ["candidate_diff_report.v1", "candidate_rejection_report.v1"] or
      Enum.any?(
        [
          report["trust_boundary"],
          get_in(report, ["provenance", "trust_boundary"]),
          get_in(report, ["metadata", "trust_boundary"]),
          report["_source_report_trust_boundary"]
        ],
        &branch_boundary?/1
      )
  end

  defp branch_local?(_report), do: false

  defp branch_boundary?("branch_" <> _rest), do: true
  defp branch_boundary?("live_branch_" <> _rest), do: true
  defp branch_boundary?(_boundary), do: false

  defp direct_path?("mission_state." <> rest),
    do: not String.starts_with?(rest, ["source_result_artifact.", "result_artifact."])

  defp direct_path?(_path), do: false

  # `mission_state.(source_)result_artifact.<report key>` without a trailing `[index]`.
  defp repeated_path?("mission_state." <> rest) do
    case rest do
      "source_result_artifact." <> report -> not Regex.match?(~r/\[\d+\]$/, report)
      "result_artifact." <> report -> not Regex.match?(~r/\[\d+\]$/, report)
      _ -> false
    end
  end

  defp repeated_path?(_path), do: false
end
