defmodule Orbital.Replanning.DerivedBranchOrchestration do
  @moduledoc false

  alias Orbital.CampaignEvidence.Families.LinkCapacity.Branches, as: LinkCapacityBranches

  alias Orbital.CampaignEvidence.Families.Collect

  alias Orbital.Replanning.BranchCollection
  alias Orbital.CampaignEvidence.SchedulerHandoffPressureBranches
  alias Orbital.CampaignEvidence.CollectionLatencyBranches
  alias Orbital.CampaignEvidence.DerivedActivityPressureBranches
  alias Orbital.Replanning.DerivedBranchCollection
  alias Orbital.CampaignEvidence.DerivedContactPressureBranches

  alias Orbital.CampaignEvidence.DegradedSpacecraftBranches.Derived,
    as: DerivedDegradedSpacecraftBranches

  alias Orbital.CampaignEvidence.DerivedGroundNetworkBranches
  alias Orbital.CampaignEvidence.DerivedObjectivePressureBranches
  alias Orbital.CampaignEvidence.DerivedOperationalReviewPressureBranches
  alias Orbital.CampaignEvidence.DerivedResourcePressureBranches
  alias Orbital.CampaignEvidence.DerivedReviewReadinessPressureBranches
  alias Orbital.CampaignEvidence.DerivedStationPressureBranches
  alias Orbital.CampaignEvidence.DerivedTimelinePressureBranches
  alias Orbital.CampaignEvidence.DownlinkConstrainedBranches
  alias Orbital.CampaignEvidence.FuelPreservationBranches
  alias Orbital.CampaignEvidence.OperationalFeedbackBranches
  alias Orbital.CampaignEvidence.TargetObjectiveBranches

  def merge(
        branches,
        _prior_plan,
        _mission_state,
        _operational_feedback,
        _operational_feedback_provenance,
        %{"derive_branches" => false}
      ),
      do: branches

  def merge(
        branches,
        prior_plan,
        mission_state,
        operational_feedback,
        operational_feedback_provenance,
        policy
      ) do
    individual_derived =
      []
      |> Kernel.++(DerivedDegradedSpacecraftBranches.build(mission_state))
      |> Kernel.++(DerivedGroundNetworkBranches.build(mission_state, prior_plan))
      |> Kernel.++(DerivedStationPressureBranches.build(prior_plan, mission_state))
      |> Kernel.++(
        OperationalFeedbackBranches.branches(
          mission_state,
          prior_plan,
          operational_feedback,
          operational_feedback_provenance,
          policy
        )
      )
      |> Kernel.++(DerivedResourcePressureBranches.build(prior_plan, mission_state, policy))
      |> Kernel.++(DerivedContactPressureBranches.build(prior_plan, mission_state))
      |> Kernel.++(DerivedReviewReadinessPressureBranches.build(prior_plan, mission_state))
      |> Kernel.++(prior_link_capacity(prior_plan))
      |> Kernel.++(mission_link_capacity(mission_state))
      |> Kernel.++(DerivedObjectivePressureBranches.build(prior_plan, mission_state))
      |> Kernel.++(DerivedTimelinePressureBranches.build(prior_plan, mission_state, policy))
      |> Kernel.++(DerivedActivityPressureBranches.build(prior_plan, mission_state))
      |> Kernel.++(
        DerivedOperationalReviewPressureBranches.build(prior_plan, mission_state, policy)
      )
      |> Kernel.++(SchedulerHandoffPressureBranches.from_prior_plan(prior_plan, policy))
      |> Kernel.++(SchedulerHandoffPressureBranches.from_mission_state(mission_state, policy))
      |> Kernel.++(FuelPreservationBranches.build(mission_state, policy))
      |> Kernel.++(TargetObjectiveBranches.build(mission_state, prior_plan, policy))
      |> Kernel.++(CollectionLatencyBranches.build(mission_state, prior_plan))
      |> Kernel.++(DownlinkConstrainedBranches.build(mission_state, prior_plan, policy))
      |> BranchCollection.dedupe_contact_intent_pressure()

    DerivedBranchCollection.merge(branches, individual_derived, policy)
  end

  defp prior_link_capacity(prior_plan) do
    prior_plan
    |> then(&Collect.prior_plan_reports(:link_capacity, &1))
    |> LinkCapacityBranches.from_reports()
    |> LinkCapacityBranches.disambiguate()
  end

  defp mission_link_capacity(mission_state) do
    mission_state
    |> then(&Collect.mission_state_reports(:link_capacity, &1))
    |> LinkCapacityBranches.from_reports()
    |> LinkCapacityBranches.disambiguate()
  end
end
