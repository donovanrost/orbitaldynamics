defmodule OrbitalDynamics.Validation.ArtifactObservations.StudyCheckpoint do
  @moduledoc false

  def build(%{} = artifact) do
    %{
      "schema_contract" => artifact["schema_contract"],
      "schema_version" => artifact["schema_version"],
      "completed_scenario_count" => artifact["completed_scenario_count"],
      "scenario_manifest_count" =>
        length(get_in(artifact, ["identity", "scenario_manifest"]) || []),
      "write_sequence" => artifact["write_sequence"],
      "study_scenario_count" => get_in(artifact, ["identity", "study", "scenario_count"])
    }
  end
end
