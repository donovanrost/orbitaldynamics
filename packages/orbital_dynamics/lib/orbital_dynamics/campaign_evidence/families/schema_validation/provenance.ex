defmodule OrbitalDynamics.CampaignEvidence.Families.SchemaValidation.Provenance do
  @moduledoc """
  The provenance stage of the schema validation family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(error_count warning_count remediation_count)
  @validation_maps ~w(status_counts validated_contract_counts validation_mode_counts)
  @remediation_maps ~w(
    remediation_action_counts remediation_category_counts remediation_path_counts
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "schema_validation_report",
      name: "schema_validation",
      replay: %{
        contract: "schema_validation_report.v1",
        assumptions: [:import_approval],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             Enum.map(@validation_maps ++ @remediation_maps, &{&1, :map})}
        ],
        flags: [
          {:error,
           [
             {:positive_at, "status_counts", "fail"},
             {:positive_at, "status_counts", "error"},
             {:positive, "error_count"}
           ]},
          {:warning, [{:positive_at, "status_counts", "warning"}, {:positive, "warning_count"}]},
          {:remediation,
           [{:positive, "remediation_count"}, {:any_nonempty_map, @remediation_maps}]},
          {"branch_local_validation_pressure",
           [
             {:flag, :error},
             {:flag, :warning},
             {:flag, :remediation},
             {:any_nonempty_map, @validation_maps}
           ]},
          {"branch_local_schema_error_pressure", [{:flag, :error}]},
          {"branch_local_schema_warning_pressure", [{:flag, :warning}]},
          {"branch_local_remediation_pressure", [{:flag, :remediation}]}
        ]
      },
      projection: %{
        prefix: "source_report_schema_validation_",
        branch: true,
        identity: true,
        flags: ~w(
          branch_local_validation_pressure branch_local_schema_error_pressure
          branch_local_schema_warning_pressure branch_local_remediation_pressure
        ),
        fields: [
          {"status_counts", :merge_count_maps},
          {"validated_contract_counts", :merge_count_maps},
          {"mode_counts", :merge_count_maps, "validation_mode_counts"},
          {"error_count", :count},
          {"warning_count", :count},
          {"remediation_count", :count},
          {"remediation_action_counts", :merge_count_maps},
          {"remediation_category_counts", :merge_count_maps},
          {"remediation_path_counts", :merge_count_maps}
        ]
      }
    }
  end
end
