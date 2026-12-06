defmodule OrbitalDynamics.Contracts.CampaignPlanSpec.Checks do
  @moduledoc """
  Cross-field and replay checks of `campaign_plan.v2` beyond the shapes the spec derives.
  Embedded artifacts (`contract/1` fields of the spec) are validated by their own contracts.
  """

  import Orbital.Artifact.CollectionValidation, only: [validate_rows: 4]
  import Orbital.Artifact.PrimitiveValidation, only: [expect_equal: 5]

  alias OrbitalDynamics.Contracts.{
    CampaignPlanActivityContracts,
    CampaignPlanActivitySnapshotContracts,
    CampaignPlanAssumptionContracts,
    CampaignPlanSchedulerHandoffContracts,
    CampaignPlanCommandWindowContracts,
    CampaignPlanConstraintContracts,
    CampaignPlanContactAllocationContracts,
    CampaignPlanContactIntentContracts,
    CampaignPlanHorizonContracts,
    CampaignPlanIdentityContracts,
    CampaignPlanOptimizerContracts,
    CampaignPlanProposedContactContracts,
    CampaignPlanProvenanceContracts,
    CampaignPlanScoreContracts,
    CampaignPlanTargetCommitmentContracts,
    CampaignPlanTradeoffContracts,
    CampaignPlanWarningContracts
  }

  def validate(issues, artifact) when is_map(artifact) do
    issues
    |> CampaignPlanIdentityContracts.validate(artifact)
    |> expect_equal("$", artifact, "planner", "campaign_planner.v1")
    |> CampaignPlanHorizonContracts.validate(artifact)
    |> Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_report(
      "$.timeline_transition_application_report",
      Map.get(artifact, "timeline_transition_application_report")
    )
    |> OrbitalDynamics.Contracts.TimelineSourceValidation.validate_optional_timeline_activity_precondition_summaries(
      "$.timeline_activity_precondition_summaries",
      Map.get(artifact, "timeline_activity_precondition_summaries")
    )
    |> CampaignPlanScoreContracts.validate(artifact)
    |> CampaignPlanTradeoffContracts.validate(artifact)
    |> CampaignPlanOptimizerContracts.validate(artifact)
    |> CampaignPlanConstraintContracts.validate(artifact)
    |> CampaignPlanContactAllocationContracts.validate(artifact)
    |> CampaignPlanSchedulerHandoffContracts.validate(artifact)
    |> CampaignPlanCommandWindowContracts.validate(artifact)
    |> CampaignPlanTargetCommitmentContracts.validate(artifact)
    |> CampaignPlanActivityContracts.validate(artifact)
    |> CampaignPlanActivitySnapshotContracts.validate(artifact)
    |> CampaignPlanProposedContactContracts.validate(artifact)
    |> CampaignPlanContactIntentContracts.validate(artifact)
    |> CampaignPlanWarningContracts.validate(artifact)
    |> CampaignPlanAssumptionContracts.validate(artifact)
    |> CampaignPlanProvenanceContracts.validate(artifact)
    |> validate_rows(
      "$.activities",
      Map.get(artifact, "activities", []),
      &validate_activity/3
    )
    |> validate_rows(
      "$.candidate_activities",
      Map.get(artifact, "candidate_activities", []),
      &validate_activity/3
    )
    |> validate_rows(
      "$.proposed_contacts",
      Map.get(artifact, "proposed_contacts", []),
      &OrbitalDynamics.Contracts.ProposedContactContracts.validate/3
    )
    |> validate_rows(
      "$.contact_intents",
      Map.get(artifact, "contact_intents", []),
      &OrbitalDynamics.Contracts.ContactIntentContracts.validate/3
    )
    |> OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec.Checks.validate_plan(artifact)
  end

  # The activity validator reports an absent `source_window` / `scheduler_handoff` as "must be a
  # map"; the spec already reports absence ("is required"), so only present values are checked.
  defp validate_activity(issues, path, activity) do
    present =
      []
      |> Orbital.Activity.Contracts.ActivityContracts.validate(path, activity)
      |> Enum.reject(&absent?(&1, path, activity))

    present ++ issues
  end

  defp absent?(%{"message" => "must be a map", "path" => issue_path}, path, activity) do
    Enum.any?(["source_window", "scheduler_handoff"], fn field ->
      issue_path == path <> "." <> field and not is_map_key(activity, field)
    end)
  end

  defp absent?(_issue, _path, _activity), do: false
end
