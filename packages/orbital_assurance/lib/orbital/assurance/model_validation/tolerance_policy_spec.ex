defmodule Orbital.Assurance.ModelValidation.TolerancePolicySpec do
  @moduledoc """
  Contract of `validation_tolerance_policy.v1` (`Orbital.Assurance.ModelValidation.tolerance_policy/0`).

  The semantic checks keep the event-timing keys and the validation-level vocabulary honest.
  """

  use Orbital.Artifact.Spec,
    contract: "validation_tolerance_policy.v1",
    family: "validation_tolerance_policy",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, require_nested: 4]

  @levels {Orbital.Assurance.ModelValidation, :capabilities, [], :validation_levels}
  @event_timing_fields ["current_policy", "event_time_tolerance_s", "confidence", "limit"]

  schema_contract_field()
  field :comparison_model, :map, required: true
  field :event_timing, :map, required: true
  field :artifact_regressions, :map, required: true
  field :validation_levels, :map, required: true

  def semantic_checks(policy, path) do
    []
    |> require_nested(path <> ".event_timing", policy["event_timing"], @event_timing_fields)
    |> level_checks(path, policy["validation_levels"])
  end

  defp level_checks(issues, path, levels) do
    expected = Orbital.Artifact.Spec.Types.resolve_vocabulary(@levels)

    issues =
      if levels |> Map.keys() |> Enum.sort() == expected,
        do: issues,
        else: [
          error(
            path <> ".validation_levels",
            "must match validation tolerance policy level names"
          )
          | issues
        ]

    Enum.reduce(levels, issues, fn {level, description}, acc ->
      cond do
        not is_binary(description) ->
          [error("#{path}.validation_levels.#{level}", "must be a string") | acc]

        description == "" ->
          [error("#{path}.validation_levels.#{level}", "must not be empty") | acc]

        true ->
          acc
      end
    end)
  end
end
