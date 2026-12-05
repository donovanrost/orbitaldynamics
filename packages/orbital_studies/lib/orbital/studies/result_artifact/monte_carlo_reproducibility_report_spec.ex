defmodule Orbital.Studies.ResultArtifact.MonteCarloReproducibilityReportSpec do
  @moduledoc """
  Contract of `monte_carlo_reproducibility_report.v1`, the seeded-dispersion record a result
  artifact carries (`Orbital.Studies.ResultArtifact`).

  Limits come from `Orbital.Optimization.Search.MonteCarlo.capabilities/0`; the semantic
  checks require the generated scenario count to match and the ids to be distinct.
  """

  use Orbital.Artifact.Spec,
    contract: "monte_carlo_reproducibility_report.v1",
    family: "monte_carlo_reproducibility_report",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]
  import Orbital.Artifact.StableIdValidation, only: [reject_duplicate_ids: 3]

  @limits {Orbital.Optimization.Search.MonteCarlo, :capabilities, [], :known_limits}
  @limits_const {:source, {Orbital.Optimization.Search.MonteCarlo, :capabilities, []},
                 :known_limits}

  schema_contract_field()
  field :model, :string, required: true, const: "seeded_independent_normal_cartesian_dispersion"
  field :source, :string, required: true
  field :generator, :string, required: true
  field :rng, :string, required: true
  field :sampling_method, :string, required: true
  field :deterministic_seed, :boolean, required: true
  field :seed, :integer, required: true
  field :requested_count, :integer, required: true, min: 0
  field :generated_scenario_count, :integer, required: true, min: 0
  field :generated_scenario_ids, list_of(:stable_id), required: true
  field :position_sigma_km, vector(3), required: true
  field :velocity_sigma_km_s, vector(3), required: true
  field :seed_manifest, :map, required: true
  field :assumptions, :map, required: true

  field :known_limits, list_of(enum(@limits)),
    required: true,
    const: @limits_const,
    const_message: "must match Monte Carlo capability known limits"

  field :id_prefix, :string

  field :model_limits, list_of(enum(@limits)),
    const: @limits_const,
    const_message: "must match Monte Carlo capability model limits"

  def semantic_checks(report, path) do
    ids = report["generated_scenario_ids"]

    []
    |> expect_field_equals(
      path,
      report,
      "generated_scenario_count",
      length(ids),
      "must equal #{length(ids)}"
    )
    |> reject_duplicate_ids(path <> ".generated_scenario_ids", ids)
  end
end
