defmodule Orbital.Replanning.DerivedBranchCollection do
  @moduledoc false

  alias Orbital.CampaignEvidence.Families.ContactAllocation.Branches,
    as: ContactAllocationBranches

  alias Orbital.Replanning.BranchCollection
  alias Orbital.CampaignEvidence.DerivedCombinedBranches

  alias Orbital.CampaignEvidence.DegradedSpacecraftBranches.Derived,
    as: DerivedDegradedSpacecraftBranches

  alias Orbital.CampaignEvidence.DerivedGroundNetworkBranches
  alias Orbital.CampaignEvidence.MissionStateResourceConstraintBranches
  alias Orbital.CampaignEvidence.ObjectivePressureBranchIds
  alias Orbital.CampaignEvidence.StrategyBranchNormalization
  alias Orbital.CampaignEvidence.TimelinePressureBranchIds

  alias Orbital.CampaignEvidence.Families.ContactFilter.Branches,
    as: ContactFilterBranches

  alias Orbital.CampaignEvidence.Families.ResourceFilter.Branches,
    as: ResourceFilterBranches

  alias Orbital.CampaignEvidence.Families.ContactContention.Branches,
    as: ContactContentionBranches

  alias Orbital.CampaignEvidence.Families.ResourceProjection.Branches,
    as: ResourceProjectionBranches

  def merge(branches, individual_derived, policy) do
    derived =
      [BranchCollection.baseline()]
      |> Kernel.++(individual_derived)
      |> Kernel.++(DerivedCombinedBranches.build(individual_derived, policy))
      |> Enum.map(&StrategyBranchNormalization.normalize_branch/1)

    explicit_ids = MapSet.new(Enum.map(branches, & &1["id"]))

    appended =
      derived
      |> Enum.reject(&MapSet.member?(explicit_ids, &1["id"]))
      |> ResourceProjectionBranches.disambiguate()
      |> ResourceFilterBranches.disambiguate()
      |> ContactFilterBranches.disambiguate()
      |> ContactContentionBranches.disambiguate()
      |> ContactAllocationBranches.disambiguate()
      |> ObjectivePressureBranchIds.disambiguate_score_term_pressure_branch_ids()
      |> ObjectivePressureBranchIds.disambiguate_objective_satisfaction_pressure_branch_ids()
      |> ObjectivePressureBranchIds.disambiguate_objective_tradeoff_pressure_branch_ids()
      |> ObjectivePressureBranchIds.disambiguate_constraint_pressure_branch_ids()
      |> TimelinePressureBranchIds.disambiguate_timeline_integrity_pressure_branch_ids()
      |> TimelinePressureBranchIds.disambiguate_timeline_dependency_impact_pressure_branch_ids()
      |> TimelinePressureBranchIds.disambiguate_timeline_publication_pressure_branch_ids()
      |> TimelinePressureBranchIds.disambiguate_timeline_lifecycle_state_pressure_branch_ids()
      |> TimelinePressureBranchIds.disambiguate_timeline_activity_lifecycle_state_pressure_branch_ids()
      |> TimelinePressureBranchIds.disambiguate_timeline_activity_precondition_pressure_branch_ids()
      |> TimelinePressureBranchIds.disambiguate_timeline_preservation_pressure_branch_ids()
      |> TimelinePressureBranchIds.disambiguate_timeline_diff_pressure_branch_ids()
      |> TimelinePressureBranchIds.disambiguate_review_replay_pressure_branch_ids()
      |> DerivedDegradedSpacecraftBranches.disambiguate()
      |> DerivedGroundNetworkBranches.disambiguate()
      |> MissionStateResourceConstraintBranches.disambiguate()

    (branches ++ appended)
    |> BranchCollection.dedupe()
    |> Enum.sort_by(& &1["id"])
  end
end
