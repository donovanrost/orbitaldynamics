defmodule OrbitalDynamics.CampaignPlanner.ConstraintReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "constraint_report.v1",
    family: "constraint_report",
    version: 1,
    nested_contracts: [],
    schema_keywords: [
      {"allOf",
       [
         %{
           "if" => %{"properties" => %{"model" => %{"const" => "artifact_metric_threshold"}}},
           "then" => %{
             "properties" => %{
               "model_limits" => %{
                 "const" => [
                   "artifact_level_only",
                   "no_rerun_propagation",
                   "missing_or_nil_values_fail",
                   "numeric_threshold_violations_can_be_warnings",
                   "uses_report_metric_rows"
                 ]
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "model" => %{"const" => "campaign_planner_local_constraint_summary"}
             }
           },
           "then" => %{
             "properties" => %{
               "model_limits" => %{
                 "const" => [
                   "planner_local_constraints_only",
                   "evaluated_after_candidate_generation_filters",
                   "resource_projection_constraints_are_planning_grade",
                   "link_capacity_constraints_are_fixed_rate_summaries",
                   "not_a_general_constraint_solver"
                 ]
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "model" => %{"const" => "campaign_repair_local_constraint_summary"}
             }
           },
           "then" => %{
             "properties" => %{
               "model_limits" => %{
                 "const" => [
                   "planner_local_constraints_only",
                   "evaluated_after_candidate_generation_filters",
                   "resource_projection_constraints_are_planning_grade",
                   "link_capacity_constraints_are_fixed_rate_summaries",
                   "not_a_general_constraint_solver"
                 ]
               }
             }
           }
         }
       ]}
    ]

  schema_contract_field()

  field :model,
        enum([
          "artifact_metric_threshold",
          "campaign_planner_local_constraint_summary",
          "campaign_repair_local_constraint_summary"
        ]),
        required: true

  field :constraint_count, :integer, required: true, min: 0
  field :row_count, :integer, required: true, min: 0
  field :status, :string, required: true
  field :status_counts, :map, required: true

  field :rows, list_of(:object), required: true do
    field :constraint_id, :stable_id, required: true
    field :scenario_id, :stable_id, required: true
    field :metric, :string, required: true
    field :operator, enum(["<", "<=", "==", ">=", ">"]), required: true
    field :threshold, :number, required: true
    field :status, enum(["pass", "fail", "warning"]), required: true
    field :score, :number
    field :value, :number
  end

  field :assumptions, :map, required: true

  field :model_limits, list_of(:string),
    schema: %{
      "items" => %{
        "enum" => [
          "artifact_level_only",
          "evaluated_after_candidate_generation_filters",
          "link_capacity_constraints_are_fixed_rate_summaries",
          "missing_or_nil_values_fail",
          "no_rerun_propagation",
          "not_a_general_constraint_solver",
          "numeric_threshold_violations_can_be_warnings",
          "planner_local_constraints_only",
          "resource_projection_constraints_are_planning_grade",
          "uses_report_metric_rows"
        ],
        "type" => "string"
      }
    }

  # Transitional bridge (SPEC_GUIDE, "Bridging"): cross-field and replay checks stay in the
  # hand-written validator; primitive field checks are derived above and run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.CampaignPlanner.ConstraintReportSpec.Checks.validate_semantics(
        [],
        path,
        artifact
      )
end
