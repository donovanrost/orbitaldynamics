defmodule OrbitalDynamics.CampaignPlanner.DerivedResourcePressureBranches do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.{
    MissionStateResourceConstraintBranches,
    ResourceFilterSourceReports,
    ResourceProjectionSourceReports
  }

  alias OrbitalDynamics.CampaignEvidence.Families.ResourceFilter.Branches,
    as: ResourceFilterBranches

  alias OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.Branches,
    as: ResourceProjectionBranches

  def build(prior_plan, mission_state, policy) do
    []
    |> Kernel.++(MissionStateResourceConstraintBranches.power(mission_state, policy))
    |> Kernel.++(MissionStateResourceConstraintBranches.thermal(mission_state, policy))
    |> Kernel.++(MissionStateResourceConstraintBranches.payload(mission_state))
    |> Kernel.++(MissionStateResourceConstraintBranches.antenna(mission_state))
    |> Kernel.++(prior_resource_projection(prior_plan, policy))
    |> Kernel.++(mission_resource_projection(mission_state, policy))
    |> Kernel.++(prior_resource_filter(prior_plan))
    |> Kernel.++(mission_resource_filter(mission_state))
  end

  defp prior_resource_projection(prior_plan, policy) do
    prior_plan
    |> ResourceProjectionSourceReports.prior_plan_reports()
    |> ResourceProjectionBranches.from_reports(policy)
  end

  defp mission_resource_projection(mission_state, policy) do
    mission_state
    |> ResourceProjectionSourceReports.reports()
    |> ResourceProjectionBranches.from_reports(policy)
  end

  defp prior_resource_filter(prior_plan) do
    prior_plan
    |> ResourceFilterSourceReports.prior_plan_reports()
    |> ResourceFilterBranches.from_reports()
  end

  defp mission_resource_filter(mission_state) do
    mission_state
    |> ResourceFilterSourceReports.reports()
    |> ResourceFilterBranches.from_reports()
  end
end
