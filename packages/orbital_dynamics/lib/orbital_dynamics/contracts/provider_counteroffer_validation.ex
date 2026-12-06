defmodule OrbitalDynamics.Contracts.ProviderCounterofferValidation do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  def validate_optional_report(issues, _path, nil), do: issues

  def validate_optional_report(issues, path, %{} = report),
    do: validate_report(issues, path, report)

  def validate_optional_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_optional_plan_impact_summary(issues, _path, nil), do: issues

  def validate_optional_plan_impact_summary(issues, path, %{} = summary),
    do: validate_plan_impact_summary(issues, path, summary)

  def validate_optional_plan_impact_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_review_summary(issues, _path, nil), do: issues

  def validate_optional_review_summary(issues, path, %{} = summary),
    do: validate_review_summary(issues, path, summary)

  def validate_optional_review_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_import_readiness_summary(issues, _path, nil), do: issues

  def validate_optional_import_readiness_summary(issues, path, %{} = summary),
    do: validate_import_readiness_summary(issues, path, summary)

  def validate_optional_import_readiness_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_report(issues, path, artifact),
    do: validate(issues, path, artifact, "provider_counteroffer_report.v2")

  def validate_review_summary(issues, path, artifact),
    do: validate(issues, path, artifact, "provider_counteroffer_review_summary.v1")

  def validate_import_readiness_summary(issues, path, artifact),
    do: validate(issues, path, artifact, "provider_counteroffer_import_readiness_summary.v1")

  def validate_plan_impact_summary(issues, path, artifact),
    do: validate(issues, path, artifact, "provider_counteroffer_plan_impact_summary.v1")

  defp validate(issues, path, artifact, contract_name),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, contract_name, artifact)
end
