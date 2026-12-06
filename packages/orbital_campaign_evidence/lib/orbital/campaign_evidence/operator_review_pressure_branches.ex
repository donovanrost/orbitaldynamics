defmodule Orbital.CampaignEvidence.OperatorReviewPressureBranches do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.Families.LinkCapacity.Branches, as: LinkCapacityBranches

  alias Orbital.CampaignEvidence.SchedulerHandoffDirectPressureBranches
  alias Orbital.CampaignEvidence.CandidateDiffPressureEvents
  alias Orbital.CampaignEvidence.CommandWindowOperationalFeedback
  alias Orbital.CampaignEvidence.ConstraintPressureBranches

  alias Orbital.CampaignEvidence.ContactIntentRows.PressureBranches,
    as: ContactIntentPressureBranches

  alias Orbital.CampaignEvidence.ManeuverReviewOperationalFeedback
  alias Orbital.CampaignEvidence.ObjectiveSatisfactionPressureBranches
  alias Orbital.CampaignEvidence.ObjectiveTradeoffPressureBranches
  alias Orbital.CampaignEvidence.OperationalTimelinePressureEvents
  alias Orbital.CampaignEvidence.OperatorReviewSourceReports
  alias Orbital.CampaignEvidence.RealizedFeedbackPressureEvents
  alias Orbital.CampaignEvidence.RefreshBudgetPressureEvents
  alias Orbital.CampaignEvidence.RefreshFreshnessPressureEvents
  alias Orbital.CampaignEvidence.ContactIntentRows.ReviewRowSources
  alias Orbital.CampaignEvidence.ScoreTermPressureBranches
  alias Orbital.CampaignEvidence.StationCalendarReviewRows
  alias Orbital.CampaignEvidence.TimelineDiffPressureEvents
  alias Orbital.CampaignEvidence.TimelineDiffReviewRows

  alias Orbital.CampaignEvidence.Families.ContactFilter.Branches,
    as: ContactFilterBranches

  alias Orbital.CampaignEvidence.Families.ResourceFilter.Branches,
    as: ResourceFilterBranches

  alias Orbital.CampaignEvidence.Families.ContactAllocation.Fanout,
    as: ContactAllocationFanout

  alias Orbital.CampaignEvidence.Families.ContactContention.Branches,
    as: ContactContentionBranches

  alias Orbital.CampaignEvidence.Families.ResourceProjection.Branches,
    as: ResourceProjectionBranches

  def from_row(
        %{"review_type" => "objective_satisfaction_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.objective_satisfaction(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> ObjectiveSatisfactionPressureBranches.branch(
      "#{source_prefix}.#{source_suffix}",
      index
    )
  end

  def from_row(
        %{"review_type" => "objective_tradeoff_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.objective_tradeoff(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> ObjectiveTradeoffPressureBranches.branch(
      "#{source_prefix}.#{source_suffix}",
      index
    )
  end

  def from_row(
        %{"review_type" => "constraint_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.constraint(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> ConstraintPressureBranches.branch("#{source_prefix}.#{source_suffix}", index)
  end

  def from_row(
        %{"review_type" => "timeline_diff_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = TimelineDiffReviewRows.source(row)

    source
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> timeline_diff_pressure_branch("#{source_prefix}.#{source_suffix}", index)
  end

  def from_row(
        %{"review_type" => "operational_timeline_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.operational_timeline(row)

    source
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> OperationalTimelinePressureEvents.pressure_branch(
      "#{source_prefix}.#{source_suffix}",
      index
    )
  end

  def from_row(
        %{"review_type" => "candidate_diff_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.candidate_diff(row)

    source
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> CandidateDiffPressureEvents.pressure_branch(
      "#{source_prefix}.#{source_suffix}",
      index
    )
  end

  def from_row(
        %{"review_type" => "refresh_budget_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.refresh_budget(row)

    source
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> RefreshBudgetPressureEvents.pressure_branch(
      "#{source_prefix}.#{source_suffix}",
      index
    )
  end

  def from_row(
        %{"review_type" => "freshness_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.freshness(row)

    source
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> RefreshFreshnessPressureEvents.pressure_branch(
      "#{source_prefix}.#{source_suffix}",
      index
    )
  end

  def from_row(
        %{"review_type" => "plan_delta_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = TimelineDiffReviewRows.plan_delta_source(row)

    source
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> timeline_diff_pressure_branch("#{source_prefix}.#{source_suffix}", index)
  end

  def from_row(
        %{"review_type" => "command_window_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.command_window(row)

    source
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> CommandWindowOperationalFeedback.pressure_branch(
      "#{source_prefix}.#{source_suffix}",
      index
    )
  end

  def from_row(
        %{"review_type" => "maneuver_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.maneuver_review(row)

    source
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> ManeuverReviewOperationalFeedback.pressure_branch(
      "#{source_prefix}.#{source_suffix}",
      index
    )
  end

  def from_row(
        %{"review_type" => "realized_feedback"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.realized_feedback(row)

    source
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> RealizedFeedbackPressureEvents.pressure_branch(
      "#{source_prefix}.#{source_suffix}",
      index
    )
  end

  def from_row(
        %{"review_type" => "resource_projection_review"} = row,
        _index,
        policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.resource_projection(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> ResourceProjectionBranches.build(
      "#{source_prefix}.#{source_suffix}",
      policy
    )
  end

  def from_row(
        %{"review_type" => "link_capacity_review"} = row,
        _index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.link_capacity(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> Map.put_new("source_report", "operator_review_package")
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> LinkCapacityBranches.build("#{source_prefix}.#{source_suffix}")
  end

  def from_row(
        %{"review_type" => "contact_allocation_review"} = row,
        _index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.contact_allocation(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> contact_allocation_pressure_branch("#{source_prefix}.#{source_suffix}")
  end

  def from_row(
        %{"review_type" => "contact_allocation_capacity_pack_review"} = row,
        _index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.contact_allocation_capacity_pack(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> SchedulerHandoffDirectPressureBranches.capacity_pack_branches(
      "#{source_prefix}.#{source_suffix}"
    )
  end

  def from_row(
        %{"review_type" => "contact_intent_review"} = row,
        _index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.contact_intent(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> ContactIntentPressureBranches.build("#{source_prefix}.#{source_suffix}")
  end

  def from_row(
        %{"review_type" => "station_calendar_review"} = row,
        _index,
        _policy,
        source_prefix
      ) do
    StationCalendarReviewRows.pressure_branches(
      row,
      OperatorReviewSourceReports.Rows.trust_boundary(row),
      source_prefix
    )
  end

  def from_row(
        %{"review_type" => "contact_contention_recommendation"} = row,
        _index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = contact_contention_recommendation_source(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> Map.put_new("review_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> contact_contention_resolution_pressure_branches("#{source_prefix}.#{source_suffix}")
  end

  def from_row(
        %{"review_type" => "contact_suppression"} = row,
        _index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.contact_suppression(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> ContactFilterBranches.build("#{source_prefix}.#{source_suffix}")
  end

  def from_row(
        %{"review_type" => "resource_suppression"} = row,
        _index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.resource_suppression(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> ResourceFilterBranches.build("#{source_prefix}.#{source_suffix}")
  end

  def from_row(
        %{"review_type" => "score_term_review"} = row,
        index,
        _policy,
        source_prefix
      ) do
    {source, source_suffix} = ReviewRowSources.score_term(row)

    source
    |> Encoding.stringify_keys()
    |> Map.put_new("approval_status", row["approval_status"])
    |> OperatorReviewSourceReports.Rows.put_source_report_trust_boundary(row)
    |> ScoreTermPressureBranches.branch("#{source_prefix}.#{source_suffix}", index)
  end

  def from_row(_row, _index, _policy, _source_prefix), do: []

  defp contact_contention_recommendation_source(%{"source_recommendation" => %{} = source})
       when map_size(source) > 0,
       do: {source, "source_recommendation"}

  defp contact_contention_recommendation_source(row),
    do: {row, "contact_contention_recommendation"}

  defp timeline_diff_pressure_branch(row, source_path, index) do
    TimelineDiffPressureEvents.pressure_branch(
      row,
      source_path,
      index,
      %{}
    )
  end

  defp contact_allocation_pressure_branch(row, source_path) do
    ContactAllocationFanout.branches(row, source_path)
  end

  defp contact_contention_resolution_pressure_branches(recommendation, source_path) do
    ContactContentionBranches.resolution(recommendation, source_path)
  end
end
