defmodule OrbitalDynamics.CampaignEvidence.Families.ContactContentionResolution.Collect do
  @moduledoc """
  Contact contention resolution reports (`contact_contention_resolution_report.v1`) and their
  summaries.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    report_keys = Collect.keys(["contact_contention_resolution_report"])
    summary_keys = Collect.keys(["contact_contention_resolution_summary"])
    keys = report_keys ++ summary_keys

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:fun, &report_from_summary/1},
          {:report,
           [
             {:all,
              [
                {:list, ["recommendations"]},
                {:contract, [nil, "contact_contention_resolution_report.v1"]}
              ]},
             {:field_in, "source_summary_schema_contract",
              ["contact_contention_resolution_summary.v1"]}
           ]}
        ],
        review: %{
          type: "contact_contention_recommendation",
          action: "review_contact_contention_resolution",
          rows_key: "source_recommendation",
          embedded: ["source_recommendation"],
          defaults: [
            {"group_id", ["subject_id"]},
            {"selected_contact_id", ["selected_contact_id"]},
            {"deferred_contact_ids", ["deferred_contact_ids"]},
            {"review_status", ["review_status", "approval_status"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "contact_contention_resolution_report.v1",
              "model" => "preserved_contact_contention_resolution_recommendations"
            },
            rows: {"recommendations", "recommendation_count"}
          }
        }
      },
      planner: %{
        keys: report_keys,
        summary_keys: Enum.reverse(summary_keys)
      }
    }
  end

  defp report_from_summary(report) do
    if report["model"] == "artifact_only_contact_contention_resolution_summary" or
         report["schema_contract"] == "contact_contention_resolution_summary.v1" do
      SourceReportSummary.ContactContentionResolution.report_from_summary(report)
    end
  end
end
