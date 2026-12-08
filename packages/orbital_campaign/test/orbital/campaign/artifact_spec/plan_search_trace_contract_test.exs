defmodule Orbital.Campaign.ArtifactSpec.PlanSearchTraceContractTest do
  @moduledoc """
  `campaign_plan_search_trace.v1` has no valid instance in `study_results/` (only registry
  rows), so the trace is built by the planner, as the producer emits it.
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations
  alias Orbital.Campaign.Planner.PlanSearchTraceSpec
  alias Orbital.Campaign.Validation.Level5ContractFixtures

  @name "campaign_plan_search_trace.v1"

  test "the catalogue resolves the spec and accepts a built trace" do
    assert {:ok, PlanSearchTraceSpec, _contract} = Orbital.Artifact.Catalog.fetch(@name)

    assert_valid_artifact(Level5ContractFixtures.campaign_plan_search_trace_fixture(),
      contract: @name
    )
  end

  test "every single-field breakage of a built trace is rejected" do
    result =
      Mutations.check(
        PlanSearchTraceSpec,
        Level5ContractFixtures.campaign_plan_search_trace_fixture()
      )

    assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
    assert result.base != :none
    assert result.total > 20
  end
end
