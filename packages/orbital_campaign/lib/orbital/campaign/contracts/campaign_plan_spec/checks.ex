defmodule Orbital.Campaign.Contracts.CampaignPlanSpec.Checks do
  @moduledoc """
  Cross-field and replay checks of `campaign_plan.v2` beyond the shapes the spec derives.
  Embedded artifacts (`contract/1` fields of the spec) are validated by their own contracts.
  """

  import Orbital.Artifact.CollectionValidation, only: [validate_rows: 4]
  import Orbital.Artifact.PrimitiveValidation, only: [expect_equal: 5]

  alias Orbital.{
    Campaign.Contracts.CampaignPlanActivityContracts,
    Campaign.Contracts.CampaignPlanActivitySnapshotContracts,
    Campaign.Contracts.CampaignPlanAssumptionContracts,
    Review.Contracts.CampaignPlanSchedulerHandoffContracts,
    Campaign.Contracts.CampaignPlanCommandWindowContracts,
    Campaign.Contracts.CampaignPlanConstraintContracts,
    Campaign.Contracts.CampaignPlanContactAllocationContracts,
    Campaign.Contracts.CampaignPlanContactIntentContracts,
    Campaign.Contracts.CampaignPlanHorizonContracts,
    Campaign.Contracts.CampaignPlanIdentityContracts,
    Campaign.Contracts.CampaignPlanOptimizerContracts,
    Campaign.Contracts.CampaignPlanProposedContactContracts,
    Campaign.Contracts.CampaignPlanProvenanceContracts,
    Campaign.Contracts.CampaignPlanScoreContracts,
    Campaign.Contracts.CampaignPlanTargetCommitmentContracts,
    Campaign.Contracts.CampaignPlanTradeoffContracts,
    Campaign.Contracts.CampaignPlanWarningContracts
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
    |> Orbital.Review.Contracts.TimelineSourceValidation.validate_optional_timeline_activity_precondition_summaries(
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
      &Orbital.Campaign.Contracts.ProposedContactContracts.validate/3
    )
    |> validate_rows(
      "$.contact_intents",
      Map.get(artifact, "contact_intents", []),
      &Orbital.Campaign.Contracts.ContactIntentContracts.validate/3
    )
    |> Orbital.Campaign.Planner.PlanSearchTraceSpec.Checks.validate_plan(artifact)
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
