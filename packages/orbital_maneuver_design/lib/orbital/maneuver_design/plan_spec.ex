defmodule Orbital.ManeuverDesign.PlanSpec do
  @moduledoc "Contract for a converged maneuver design."
  use Orbital.Artifact.Spec,
    contract: "maneuver_design_plan.v1",
    family: "maneuver_design_plan",
    version: 1,
    nested_contracts: []

  alias Orbital.Artifact.PrimitiveValidation, as: Validation

  schema_contract_field()
  field(:problem_fingerprint, :string, required: true)
  field(:provenance, :map, required: true)
  field(:impulsive_seed_delta_v_km_s, :number, min: 0)
  field(:delta_v_above_seed_km_s, :number)
  field(:seed, :string, required: true)
  field(:status, :string, required: true, const: "converged")

  field :goals, list_of(:object), required: true do
    field(:target, :number, required: true)
    field(:achieved, :number, required: true)
    field(:residual, :number, required: true)
    field(:tolerance, :number, required: true)
  end

  field :controls, list_of(:object), required: true do
    field(:parameter, :string, required: true)
    field(:scale, :number, required: true)
    field(:lower, :number, required: true)
    field(:upper, :number, required: true)
    field(:max_step, :number, required: true)
  end

  field :burns, list_of(:object), required: true do
    field(:type, :string, required: true)
    field(:epoch_scale, :string, required: true)
    field(:frame, :string, required: true)
    field(:mass_before_kg, :number, required: true, min: 0)
    field(:mass_after_kg, :number, required: true, min: 0)
    field(:epoch_s, :number, required: true)
    field(:delta_v_magnitude_km_s, :number, required: true)
    field(:propellant_used_kg, :number, required: true)
  end

  field(:history, list_of(:map), required: true)
  field(:total_delta_v_km_s, :number, required: true, min: 0)
  field(:propellant_used_kg, :number, required: true, min: 0)

  def semantic_checks(plan, path) do
    residual_errors =
      for {goal, index} <- Enum.with_index(plan["goals"]),
          goal["tolerance"] <= 0 or abs(goal["residual"]) > goal["tolerance"],
          do:
            Validation.error(
              "#{path}.goals[#{index}]",
              "converged residual must meet a positive tolerance"
            )

    totals = [
      {"total_delta_v_km_s", "delta_v_magnitude_km_s"},
      {"propellant_used_kg", "propellant_used_kg"}
    ]

    Enum.reduce(totals, residual_errors, fn {field, component}, issues ->
      expected = Enum.sum_by(plan["burns"], &Map.fetch!(&1, component))

      Validation.expect_field_equals(
        issues,
        path,
        plan,
        field,
        expected,
        "must equal the sum over burns"
      )
    end)
  end
end

defmodule Orbital.ManeuverDesign.ArtifactCatalog do
  @moduledoc "Maneuver design artifact contracts."
  @behaviour Orbital.Artifact.Catalog
  @impl true
  def contract_modules, do: [Orbital.ManeuverDesign.PlanSpec]
end
