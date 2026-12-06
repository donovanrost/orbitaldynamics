defmodule OrbitalDynamics.CampaignEvidence.Families.QualityGate.Collect do
  @moduledoc """
  Quality gate reports (`quality_gate_report.v2`) and the operational quality gate summaries
  that are preserved as reports. Reports found in a result artifact also inherit its trust
  boundary into `trust_boundaries`.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CampaignEvidence.Families.QualityGate.Summaries
  alias OrbitalDynamics.CandidateRefresh.ResultArtifactTrustBoundary

  @gate_counts ~w(gate_count passed_gate_count review_gate_count analysis_gate_count
                  blocked_gate_count gate_status_counts gate_classification_counts)

  @doc "The summary keys, which the `QualityGateSummary` family declares for the planner."
  def summary_keys do
    Collect.keys(
      ~w(operational_quality_gate_summary operational_quality_gate_unavailable_resource_summary
         operational_quality_gate_operator_training_summary
         operational_quality_gate_schema_validation_summary
         operational_quality_gate_import_readiness_summary)
    )
  end

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    report_keys = Collect.keys(["quality_gate_report"])
    keys = report_keys ++ summary_keys()

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        inherit: &ResultArtifactTrustBoundary.inherit_quality_gate/2,
        rules: [
          {:report,
           [
             {:all,
              [
                {:contract, [nil, "quality_gate_report.v2"]},
                [{:present, ~w(readiness_level import_classification)}, {:keys, @gate_counts}]
              ]}
           ]},
          {:fun, &Summaries.report/1}
        ]
      },
      planner: %{
        prior_lists: true,
        keys: report_keys,
        order: :key_major,
        prior_self: {"quality_gate_report.v2", :inherit}
      }
    }
  end
end
