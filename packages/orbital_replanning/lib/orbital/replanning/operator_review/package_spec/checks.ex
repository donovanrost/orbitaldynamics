defmodule Orbital.Replanning.OperatorReview.PackageSpec.Checks do
  @moduledoc """
  Checks of `operator_review_package.v2` beyond the shapes `OperatorReview.PackageSpec` derives:
  authority boundary, package counts and every review row.
  """

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, require_fields: 4]
  import Orbital.Artifact.CollectionValidation, only: [sanitize_list_field: 4]

  @operator_review_package "operator_review_package.v2"

  def validate_optional_package_at(issues, _path, nil), do: issues

  def validate_optional_package_at(issues, path, %{} = package),
    do: validate_package(issues, path, package)

  def validate_optional_package_at(issues, path, _package),
    do: [error(path, "must be an object") | issues]

  def validate_package(issues, path, package) do
    {issues, package} = sanitize_list_field(issues, path, package, "rows")

    issues
    |> require_fields(path, package, required_fields())
    |> validate_package_semantics(path, package)
  end

  @doc """
  The checks of `operator_review_package.v2` that `OperatorReview.PackageSpec` does not derive
  (required fields and the field types are declared by the spec).
  """
  def validate_package_semantics(issues, path, package) do
    issues
    |> Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate_operator_review_boundary(
      path,
      package
    )
    |> validate_package(
      path,
      package,
      Orbital.Review.OperatorReview.capabilities().source_artifact_types,
      Orbital.Review.OperatorReview.model_limits(),
      package_callbacks()
    )
  end

  def validate_package(
        issues,
        path,
        package,
        source_artifact_types,
        model_limits,
        callbacks
      ) do
    Orbital.Review.Contracts.OperatorReviewPackageContracts.validate(
      issues,
      path,
      package,
      source_artifact_types,
      model_limits,
      callbacks
    )
  end

  def validate_row(issues, path, row) do
    validate_row(
      issues,
      path,
      row,
      Orbital.Review.OperatorReview.capabilities().review_types,
      Orbital.Contacts.GroundNetwork.StationCalendar.capabilities().provider_counteroffer_negotiation_states
    )
  end

  def validate_row(issues, path, row, review_types, counteroffer_states) do
    issues
    |> Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate_operator_review_row_boundary(
      path,
      row
    )
    |> Orbital.Replanning.Contracts.OperatorReviewRowContracts.validate(
      path,
      row,
      review_types,
      counteroffer_states
    )
  end

  defp package_callbacks do
    [
      validate_contact_allocation_expiration_handoff_summary:
        &Orbital.Review.Contracts.ContactAllocationHandoffContracts.validate_expiration_summary/3,
      validate_quality_gate_handoff_summary:
        &Orbital.Review.Contracts.QualityGateHandoffContracts.validate_summary/3,
      validate_operator_review_row: &validate_row/3,
      validate_suppression_duplicate_handoff_groups:
        &Orbital.Review.Contracts.SuppressionHandoffContracts.validate_duplicate_groups/3
    ]
  end

  defp required_fields do
    Orbital.Replanning.OperatorReview.PackageSpec.contracts()
    |> Map.fetch!(@operator_review_package)
    |> Map.fetch!("required_fields")
  end
end
