defmodule Orbital.Replanning.ArtifactSpec.C5bSchemaTest do
  @moduledoc """
  The exported schema files of the C5b planning artifacts equal the schemas derived from their
  specs (which live in orbital_planning, with their validator equivalence tests).
  """

  use ExUnit.Case, async: true

  alias Orbital.Artifact.Spec.Equivalence

  @schemas Path.expand("../../../../schemas", __DIR__)

  # Contract versions after F8 (the scheduler-handoff vocabulary bumped these); others are v1.
  @bumped ~w(approval_requirement maneuver_review_report operational_timeline_report planned_activity
             policy_decision timeline_activity_lifecycle_state timeline_activity_state
             timeline_dependency_impact_summary timeline_diff_report timeline_integrity_report
             timeline_publication_summary timeline_transition_application_report
             timeline_transition_application_summary)
  @versions Map.new(
              ~w(activity_template approval_requirement authority_context maneuver_recommendation
                 maneuver_review_report operational_timeline_report planned_activity policy_decision
                 timeline_activity_approval_state timeline_activity_lifecycle_state
                 timeline_activity_precondition_summary timeline_activity_state
                 timeline_activity_status_state timeline_dependency_impact_summary
                 timeline_diff_report timeline_diff_summary timeline_integrity_report
                 timeline_lifecycle_state_summary timeline_preservation_report
                 timeline_preservation_status timeline_publication_summary timeline_revision
                 timeline_transition_application_report timeline_transition_application_summary),
              &{&1, if(&1 in @bumped, do: 2, else: 1)}
            )

  for name <-
        ~w(activity_template approval_requirement authority_context maneuver_recommendation
           maneuver_review_report operational_timeline_report planned_activity policy_decision
           timeline_activity_approval_state timeline_activity_lifecycle_state
           timeline_activity_precondition_summary timeline_activity_state
           timeline_activity_status_state timeline_dependency_impact_summary timeline_diff_report
           timeline_diff_summary timeline_integrity_report timeline_lifecycle_state_summary
           timeline_preservation_report timeline_preservation_status timeline_publication_summary
           timeline_revision timeline_transition_application_report
           timeline_transition_application_summary) do
    test "#{name}.v#{@versions[name]}: derived schema equals the checked-in schema file" do
      name = unquote(name) <> ".v#{@versions[unquote(name)]}"
      {:ok, derived} = Orbital.Artifact.JsonExport.json_schema(name)
      expected = @schemas |> Path.join("#{name}.schema.json") |> File.read!() |> JSON.decode!()

      assert Equivalence.schema_diff(expected, derived |> JSON.encode!() |> JSON.decode!()) == []
    end
  end
end
