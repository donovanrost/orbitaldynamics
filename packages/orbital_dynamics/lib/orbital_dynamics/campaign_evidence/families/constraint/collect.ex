defmodule OrbitalDynamics.CampaignEvidence.Families.Constraint.Collect do
  @moduledoc """
  Constraint reports (`constraint_report.v1`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.Constraint, as: ConstraintObjectives

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["constraint_report"])

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [{:report, [{:rows, [nil, "constraint_report.v1"]}]}],
        review: %{
          type: "constraint_review",
          action: "review_constraint",
          rows_key: "source_constraint_row",
          embedded: ["source_constraint_row"],
          defaults: [
            {"constraint_id", ["constraint_id", "subject_id", "id"]},
            {"status", ["constraint_status", "status"]},
            {"metric", ["metric"]},
            {"value", ["value"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "constraint_report.v1",
              "model" => "preserved_constraint_rows"
            },
            counts: [{"status_counts", "status", &ConstraintObjectives.status_value/1}]
          }
        }
      },
      planner: %{keys: keys, fallback: [hd(keys)]}
    }
  end
end
