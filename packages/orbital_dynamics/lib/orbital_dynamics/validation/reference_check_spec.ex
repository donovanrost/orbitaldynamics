defmodule OrbitalDynamics.Validation.ReferenceCheckSpec do
  @moduledoc """
  Contract of `validation_check.v1`: one field comparison of a reference fixture report
  (`OrbitalDynamics.Validation.ReferenceFixtureReport`).

  The semantic checks replay the comparison: status and error metric must follow from
  `expected`, `observed` and `tolerance`.
  """

  use Orbital.Artifact.Spec,
    contract: "validation_check.v1",
    family: "validation_check",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  schema_contract_field required: :standalone
  field :field, :string, required: true
  field :status, enum(["pass", "fail"]), required: true
  field :expected, :json_term, required: true
  field :observed, :json_term, required: true
  field :tolerance, :json_term, required: true, schema: %{"type" => ["number", "string"]}
  field :error, :number
  field :max_abs_error, :number

  def semantic_checks(check, path) do
    case result(check["expected"], check["observed"], check["tolerance"]) do
      {status, metric_field, metric_value} ->
        []
        |> expect_field_equals(
          path,
          check,
          "status",
          status,
          "must match expected/observed/tolerance comparison"
        )
        |> expect_field_equals(
          path,
          check,
          metric_field,
          metric_value,
          "must match expected/observed comparison error"
        )

      status ->
        expect_field_equals(
          [],
          path,
          check,
          "status",
          status,
          "must match expected/observed comparison"
        )
    end
  end

  defp result(expected, observed, tolerance)
       when is_number(expected) and is_number(observed) and is_number(tolerance) do
    error = abs(observed - expected)
    {if(error <= tolerance, do: "pass", else: "fail"), "error", error}
  end

  defp result(expected, observed, tolerance)
       when is_list(expected) and is_list(observed) and is_number(tolerance) do
    if Enum.all?(expected, &is_number/1) and Enum.all?(observed, &is_number/1) and
         length(expected) == length(observed) do
      error =
        expected
        |> Enum.zip(observed)
        |> Enum.map(fn {expected_value, observed_value} ->
          abs(observed_value - expected_value)
        end)
        |> Enum.max(fn -> 0.0 end)

      {if(error <= tolerance, do: "pass", else: "fail"), "max_abs_error", error}
    else
      if observed == expected, do: "pass", else: "fail"
    end
  end

  defp result(expected, observed, _tolerance),
    do: if(observed == expected, do: "pass", else: "fail")
end
