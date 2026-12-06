defmodule OrbitalDynamics.CampaignEvidence.Families.ProviderCounteroffer.Collect do
  @moduledoc """
  Provider counteroffer reports (`provider_counteroffer_report.v2`) and the summaries that
  stand in for them. The plan impact and import readiness summaries have their own families
  for the planner.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CampaignEvidence.Families.ProviderCounteroffer.Summaries
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    report_keys = Collect.keys(["provider_counteroffer_report"])

    summary_keys =
      Collect.keys(~w(provider_counteroffer_review_summary
                      provider_counteroffer_import_readiness_summary
                      provider_counteroffer_plan_impact_summary))

    keys = report_keys ++ summary_keys

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        build_order: :direct_first,
        rules: [
          {:report, [{:rows, [nil, "provider_counteroffer_report.v2"]}]},
          {:fun, &Summaries.report/1}
        ],
        review: %{
          type: "provider_counteroffer_review",
          action: "review_provider_counteroffer",
          rows_key: "source_provider_counteroffer",
          embedded: ["source_provider_counteroffer"],
          defaults: [
            {"provider_counteroffer_id", ["provider_counteroffer_id", "subject_id"]},
            {"provider_counteroffer_status", ["provider_counteroffer_status", "status"]},
            {"required_operator_action", [{:fun, &required_action/1}]},
            {"reviewable", [{:fun, &reviewable?/1}]}
          ],
          row: &eligible_row/1,
          report: %{
            fields: %{
              "schema_contract" => "provider_counteroffer_report.v2",
              "model" => "preserved_provider_counteroffer_rows"
            },
            rows: {"rows", "counteroffer_count"},
            counts: [
              {"counteroffer_status_counts", "provider_counteroffer_status"},
              {"required_operator_action_counts", "required_operator_action"}
            ],
            extra: fn rows, _source -> cost_fields(rows) end
          }
        }
      },
      planner: %{
        keys: report_keys,
        report_keys: report_keys,
        summary_keys: Enum.filter(summary_keys, &String.contains?(&1, "review_summary")),
        fallback: [hd(report_keys)]
      }
    }
  end

  defp required_action(row) do
    row["required_operator_action"] || row["import_action"] || row["source_review_action"] ||
      "review_provider_counteroffer"
  end

  defp reviewable?(%{"reviewable" => reviewable}) when is_boolean(reviewable), do: reviewable

  defp reviewable?(row) do
    row["review_type"] == "provider_counteroffer_review" or
      row["source_review_type"] == "provider_counteroffer_review" or
      required_action(row) == "review_provider_counteroffer"
  end

  defp eligible_row(row) do
    if nonempty_binary?(row["provider_counteroffer_id"]) or
         row["required_operator_action"] == "review_provider_counteroffer",
       do: row
  end

  defp nonempty_binary?(value), do: is_binary(value) and value != ""

  defp cost_fields(rows) do
    costs =
      rows |> Enum.map(& &1["provider_counteroffer_cost_delta"]) |> Enum.filter(&is_number/1)

    deadlines =
      rows
      |> Enum.map(&ValueEncoding.numeric_value(&1["provider_counteroffer_lock_deadline_s"]))
      |> Enum.reject(&is_nil/1)

    %{
      "reviewable_count" => Enum.count(rows, & &1["reviewable"]),
      "counteroffer_cost_delta_count" => length(costs),
      "counteroffer_cost_delta_total" => Enum.sum(costs),
      "counteroffer_lock_deadline_count" =>
        Enum.count(rows, &is_number(&1["provider_counteroffer_lock_deadline_s"])),
      "earliest_counteroffer_lock_deadline_s" => Enum.min(deadlines, fn -> nil end)
    }
  end
end
