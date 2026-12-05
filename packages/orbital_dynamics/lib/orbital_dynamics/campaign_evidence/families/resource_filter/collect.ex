defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceFilter.Collect do
  @moduledoc """
  Resource filter reports (`resource_filter_report.v1`) and the resource filter summaries that
  are preserved as reports.
  """

  alias Orbital.Lineage.Aggregate
  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CampaignEvidence.Families.ResourceFilter.Summary.Report, as: SummaryReport

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    report_keys = Collect.keys(["resource_filter_report"])
    summary_keys = Collect.keys(["resource_filter_summary"])

    %{
      refresh: %{
        direct: report_keys ++ summary_keys,
        artifact_fields: [:artifact | summary_keys ++ report_keys],
        build_order: :direct_first,
        rules: [
          {:fun, &from_summary/1},
          {:report,
           [
             {:all,
              [
                {:list, ["suppressed_candidates"]},
                {:contract, [nil, "resource_filter_report.v1"]}
              ]},
             {:field_in, "source_summary_schema_contract", ["resource_filter_summary.v1"]}
           ]}
        ],
        review: %{
          type: "resource_suppression",
          action: "review_resource_suppression",
          rows_key: "source_resource_suppression",
          embedded: ["source_resource_suppression"],
          defaults: [
            {"id", ["activity_id", "subject_id", "id"]},
            {"spacecraft_id", ["spacecraft_id"]},
            {"suppressed_reason", ["suppressed_reason", "reason"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "resource_filter_report.v1",
              "model" => "preserved_resource_suppression_rows"
            },
            rows: nil,
            extra: &split_rows/2
          }
        }
      },
      planner: %{keys: report_keys, summary_keys: summary_keys, report_keys: report_keys}
    }
  end

  defp from_summary(summary) do
    if is_list(summary["review_rows"]) and
         (summary["model"] == "artifact_only_resource_filter_summary" or
            summary["schema_contract"] == "resource_filter_summary.v1"),
       do: SummaryReport.report_from_summary(summary)
  end

  defp split_rows(rows, _source) do
    {invalid, suppressed} = Enum.split_with(rows, &invalid_summary_input?/1)

    %{
      "suppressed_candidates" => suppressed,
      "invalid_resource_summary_inputs" => invalid,
      "suppressed_candidate_count" => length(suppressed),
      "invalid_resource_summary_input_count" => length(invalid),
      "invalid_resource_summary_input_ids" =>
        Enum.map(invalid, &(&1["resource_summary_id"] || &1["subject_id"])),
      "suppressed_reason_counts" =>
        suppressed |> Enum.map(& &1["suppressed_reason"]) |> Aggregate.token_frequencies()
    }
  end

  defp invalid_summary_input?(row) do
    row["invalid_resource_summary_input"] == true or
      row["required_operator_action"] == "review_invalid_resource_filter_summary" or
      row["action"] == "review_invalid_resource_filter_summary"
  end
end
