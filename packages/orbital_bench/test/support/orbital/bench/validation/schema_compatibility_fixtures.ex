defmodule Orbital.Bench.Validation.SchemaCompatibilityFixtures do
  @moduledoc false

  alias Orbital.Artifact.Catalog
  alias Orbital.Evidence

  # Pin the catalog owners sampled by this fixture. The distribution loads
  # additional applications when it builds the same rollup.
  @owners ~w(orbital_activity orbital_artifact orbital_assurance orbital_astro
    orbital_bench orbital_campaign orbital_components orbital_conjunction
    orbital_contacts orbital_data_storage orbital_estimation orbital_evidence
    orbital_governance orbital_link orbital_maneuver_design orbital_optimization
    orbital_orbit_data orbital_replanning orbital_resources orbital_review
    orbital_studies orbital_timeline)a

  def schema_validation_report_fixture_observations do
    "schema_validation_report.v1"
    |> Evidence.artifact_observations(schema_validation_report_fixture())
  end

  def schema_validation_report_fixture do
    read_json!("study_results/schema_validation_report_v1.json")
  end

  def schema_validation_batch_report_fixture_observations do
    "schema_validation_batch_report.v1"
    |> Evidence.artifact_observations(schema_validation_batch_report_fixture())
  end

  def schema_validation_batch_report_fixture do
    read_json!("study_results/schema_validation_batch_report_v1.json")
  end

  def schema_migration_report_fixture_observations do
    "schema_migration_report.v1"
    |> Evidence.artifact_observations(schema_migration_report_fixture())
  end

  def schema_migration_report_fixture do
    read_json!("study_results/schema_migration_report_v1.json")
  end

  def schema_migration_future_contract_fixture_observations do
    "schema_migration_report.v1"
    |> Evidence.artifact_observations(schema_migration_future_contract_fixture())
  end

  def schema_migration_future_contract_fixture do
    Orbital.Assurance.Validation.SchemaMigrationReport.build(
      contracts: fixture_contracts(),
      future_contracts: [
        %{
          "schema_contract" => "campaign_plan.v2",
          "artifact_family" => "campaign_plan",
          "schema_version" => 2,
          "required_field_count" => 4,
          "optional_field_count" => 2,
          "nested_contract_count" => 1
        }
      ]
    )
  end

  defp fixture_contracts do
    ids =
      for catalog <- Catalog.catalogs(),
          Application.get_application(catalog) in @owners,
          module <- catalog.contract_modules(),
          id <- Map.keys(module.contracts()),
          do: id

    Map.take(Catalog.contracts(), ids)
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
