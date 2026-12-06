defmodule Orbital.Campaign.Contracts.ContactIntentValidation do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  def validate_intent(issues, path, artifact),
    do: validate(issues, path, artifact, "contact_intent.v2")

  def validate_summary(issues, path, artifact),
    do: validate(issues, path, artifact, "contact_intent_summary.v2")

  def validate_optional_summary(issues, _path, nil), do: issues

  def validate_optional_summary(issues, path, %{} = summary),
    do: validate_summary(issues, path, summary)

  def validate_optional_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  defp validate(issues, path, artifact, contract_name),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, contract_name, artifact)
end
