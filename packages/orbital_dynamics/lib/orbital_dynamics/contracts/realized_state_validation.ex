defmodule OrbitalDynamics.Contracts.RealizedStateValidation do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, require_fields: 4]

  def validate_activity(issues, path, artifact),
    do: validate(issues, path, artifact, "realized_activity.v1")

  def validate_snapshot(issues, path, artifact),
    do: validate(issues, path, artifact, "realized_state_snapshot.v2")

  def validate_optional_snapshot(issues, _path, nil), do: issues

  def validate_optional_snapshot(issues, path, %{} = artifact),
    do: validate_snapshot(issues, path, artifact)

  def validate_optional_snapshot(issues, path, _artifact),
    do: [error(path, "must be an object") | issues]

  defp validate(issues, path, artifact, contract_name) do
    issues
    |> require_fields(path, artifact, required_fields(contract_name))
    |> validate_artifact(path, artifact, contract_name)
  end

  defp validate_artifact(issues, path, artifact, "realized_activity.v1"),
    do:
      OrbitalDynamics.CampaignPlanner.RealizedActivitySpec.Checks.validate(issues, path, artifact)

  defp validate_artifact(issues, path, artifact, "realized_state_snapshot.v2"),
    do:
      OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec.Checks.validate(
        issues,
        path,
        artifact
      )

  defp required_fields("realized_activity.v1"),
    do:
      required_fields(
        OrbitalDynamics.CampaignPlanner.RealizedActivitySpec,
        "realized_activity.v1"
      )

  defp required_fields("realized_state_snapshot.v2"),
    do:
      required_fields(
        OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec,
        "realized_state_snapshot.v2"
      )

  defp required_fields(spec, contract_name) do
    spec.contracts()
    |> Orbital.Artifact.ContractRegistry.fetch!(contract_name)
    |> Map.fetch!("required_fields")
  end
end
