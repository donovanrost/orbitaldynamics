defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalReadiness.Collect do
  @moduledoc """
  Operational readiness reports (`operational_readiness_report.v2`) and the readiness summaries
  that are preserved as reports. The planner finds the gate summaries in their own family.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Collect, as: Engine
  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CampaignEvidence.ReviewServices

  @summaries [
    {"artifact_only_import_eligibility_summary", "operational_import_eligibility_summary.v2"},
    {"artifact_only_operational_readiness_gate_summary", "operational_readiness_gate_summary.v2"},
    {"artifact_only_operational_execution_boundary_summary",
     "operational_execution_boundary_summary.v2"}
  ]

  @review %{type: "operational_readiness_review", action: "review_operational_readiness"}

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    report_keys = Collect.keys(["operational_readiness_report"])

    other_keys =
      Collect.keys(~w(operational_import_eligibility_summary operational_readiness_gate_summary
           operational_execution_boundary_summary))

    keys = report_keys ++ other_keys

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        build_order: :direct_first,
        rules: [
          {:as_summary, &summary?/1},
          {:report,
           [
             {:all,
              [
                {:contract, [nil, "operational_readiness_report.v2"]},
                {:present, ~w(readiness_level import_classification)}
              ]},
             {:field_in, "source_summary_schema_contract", Enum.map(@summaries, &elem(&1, 1))}
           ]}
        ],
        review: &review_report/4
      },
      planner: %{
        prior_lists: true,
        keys: report_keys,
        order: :key_major,
        prior_self: {"operational_readiness_report.v2", :inherit},
        summary_keys: other_keys
      }
    }
  end

  defp summary?(summary) do
    is_number(summary["gate_count"]) and
      Enum.any?(@summaries, fn {model, contract} ->
        summary["model"] == model or summary["schema_contract"] == contract
      end)
  end

  defp review_report(_kind, matcher, path, container) do
    container = Encoding.encode_value(container)

    case Engine.matching_rows(container, matcher, @review) do
      [] ->
        nil

      rows ->
        report =
          case Engine.embedded_reports(rows, "source_operational_readiness_report") do
            [embedded | _reports] ->
              Encoding.encode_value(embedded)

            [] ->
              container |> Map.put("rows", rows) |> ReviewServices.operational_readiness_report()
          end

        {"#{path}.rows.source_operational_readiness_report",
         report
         |> Map.put("source", "preserved_operational_readiness_review_rows")
         |> Engine.with_provenance(container)}
    end
  end
end
