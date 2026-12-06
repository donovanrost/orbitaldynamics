defmodule Orbital.Resources.Contracts.InvalidInputChecks do
  @moduledoc """
  Row check shared by the resource projection and filter reports: an input row rejected by the
  producer may only carry an operator-review `review_status`.
  """

  import Orbital.Artifact.PrimitiveValidation, only: [expect_optional_one_of: 5]

  @review_statuses [
    "operator_review_required",
    "review_required",
    "pending_operator_review",
    "ready_for_review"
  ]

  def validate(issues, path, row),
    do: expect_optional_one_of(issues, path, row, "review_status", @review_statuses)
end
