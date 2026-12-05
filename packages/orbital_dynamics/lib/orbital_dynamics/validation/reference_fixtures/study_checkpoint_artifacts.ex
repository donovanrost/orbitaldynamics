defmodule OrbitalDynamics.Validation.ReferenceFixtures.StudyCheckpointArtifacts do
  @moduledoc false

  @fixtures %{
    "fixture.artifact.study_checkpoint.v1" => %{
      "id" => "fixture.artifact.study_checkpoint.v1",
      "model_id" => "artifact.study_checkpoint.v1",
      "reference_case" => "checked-in study checkpoint artifact",
      "validation_level" => "artifact_contract",
      "fixture_type" => "curated_internal_artifact_regression",
      "inputs" => %{
        "artifact_path" => "study_results/study_checkpoint_v1.json",
        "contract" => "study_checkpoint.v1"
      },
      "expected" => %{
        "schema_contract" => "study_checkpoint.v1",
        "schema_version" => 1,
        "completed_scenario_count" => 0,
        "scenario_manifest_count" => 2,
        "write_sequence" => 0,
        "study_scenario_count" => 2
      },
      "tolerances" => %{
        "completed_scenario_count" => 0,
        "scenario_manifest_count" => 0,
        "write_sequence" => 0,
        "study_scenario_count" => 0
      },
      "evidence" => [
        "checked by OrbitalDynamics.Validation.verify_reference_fixture/2",
        "schema-linted by mix orbital_dynamics.schema.lint"
      ],
      "known_limits" => [
        "internal checked-in artifact regression of a freshly created checkpoint",
        "checks the checkpoint header, identity counts and write sequence only; payload hashes need the study"
      ]
    }
  }

  def all, do: @fixtures
end
