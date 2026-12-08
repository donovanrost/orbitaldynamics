defmodule Orbital.Assurance.ContractTest do
  @moduledoc """
  Contract tests of the assurance specs: real artifacts validate through the catalogue, and
  every single-field breakage of a real artifact is rejected (`Orbital.Artifact.Spec.Mutations`).
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations

  @artifacts Path.expand("../../fixtures/base_artifacts", __DIR__)

  for {name, spec} <- [
        {"validation_record.v1", Orbital.Assurance.ModelValidation.RecordSpec},
        {"validation_tolerance_policy.v1", Orbital.Assurance.ModelValidation.TolerancePolicySpec},
        {"model_acceptance_report.v1", Orbital.Assurance.Validation.ModelAcceptanceReportSpec},
        {"validation_safety_case_summary.v2", Orbital.Assurance.Validation.SafetyCaseSummarySpec}
      ] do
    defp artifacts(unquote(name)),
      do: @artifacts |> Path.join("#{unquote(name)}.json") |> File.read!() |> JSON.decode!()

    test "#{name}: the catalogue resolves the spec and accepts the valid real artifacts" do
      name = unquote(name)
      assert {:ok, unquote(spec), _contract} = Orbital.Artifact.Catalog.fetch(name)

      valid = Enum.filter(artifacts(name), &(unquote(spec).issues(&1, "$") == []))
      assert valid != []
      for artifact <- valid, do: assert_valid_artifact(artifact, contract: name)
    end

    test "#{name}: every single-field breakage of a real artifact is rejected" do
      result = Mutations.check(unquote(spec), artifacts(unquote(name)))
      assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
      assert result.base != :none
      assert result.total > 0
    end
  end
end
