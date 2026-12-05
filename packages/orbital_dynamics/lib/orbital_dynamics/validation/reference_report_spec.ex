defmodule OrbitalDynamics.Validation.ReferenceReportSpec do
  @moduledoc """
  Contract of `validation_reference_report.v1`: the checks of one reference fixture
  (`OrbitalDynamics.Validation.ReferenceFixtureVerification`).

  The report status and counts must follow from its checks.
  """

  use Orbital.Artifact.Spec,
    contract: "validation_reference_report.v1",
    family: "validation_reference_report",
    version: 1,
    nested_contracts: ["validation_check.v1"]

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  alias OrbitalDynamics.Validation.ReferenceCheckSpec

  schema_contract_field()
  field :fixture_id, :stable_id, required: true
  field :model_id, :stable_id, required: true

  field :validation_level,
        enum({Orbital.Assurance.ModelValidation, :capabilities, [], :validation_levels}),
        required: true

  field :status, enum(["pass", "fail"]), required: true
  field :checks, list_of(nested(ReferenceCheckSpec)), required: true
  field :status_counts, map_of(integer(min: 0)), keys: ["pass", "fail"]

  def semantic_checks(report, path) do
    checks = report["checks"]

    []
    |> expect_field_equals(
      path,
      report,
      "status",
      if(Enum.all?(checks, &(&1["status"] == "pass")), do: "pass", else: "fail"),
      "must equal nested check statuses"
    )
    |> expect_field_equals(
      path,
      report,
      "status_counts",
      checks |> Enum.map(& &1["status"]) |> Enum.reject(&is_nil/1) |> Enum.frequencies(),
      "must equal nested check status counts"
    )
  end
end
