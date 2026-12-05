defmodule OrbitalDynamics.Validation.ReferenceFixtureReportSpec do
  @moduledoc """
  Contract of `validation_reference_fixture_report.v1`
  (`OrbitalDynamics.Validation.ReferenceFixtureReport`): the reports of every curated
  reference fixture.

  The semantic checks tie the count, status and status counts to the nested reports.
  """

  use Orbital.Artifact.Spec,
    contract: "validation_reference_fixture_report.v1",
    family: "validation_reference_fixture_report",
    version: 1,
    nested_contracts: ["validation_reference_report.v1", "validation_check.v1"]

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  alias OrbitalDynamics.Validation.ReferenceReportSpec

  schema_contract_field()
  field :status, enum(["pass", "fail"]), required: true
  field :fixture_count, :integer, required: true, min: 0
  field :reports, list_of(nested(ReferenceReportSpec)), required: true
  field :status_counts, map_of(integer(min: 0)), keys: ["pass", "fail"]

  def semantic_checks(artifact, path) do
    reports = artifact["reports"]

    []
    |> expect_field_equals(
      path,
      artifact,
      "fixture_count",
      length(reports),
      "must equal reports count"
    )
    |> expect_field_equals(
      path,
      artifact,
      "status",
      if(Enum.all?(reports, &(&1["status"] == "pass")), do: "pass", else: "fail"),
      "must equal nested report statuses"
    )
    |> expect_field_equals(
      path,
      artifact,
      "status_counts",
      reports |> Enum.map(& &1["status"]) |> Enum.reject(&is_nil/1) |> Enum.frequencies(),
      "must equal nested report status counts"
    )
  end
end
