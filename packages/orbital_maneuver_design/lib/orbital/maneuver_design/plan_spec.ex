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

  field :engine, :object do
    field(:system_digest, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256())
    field(:mode, :string, required: true)
    field(:thrust_n, :number, min: 0, required: true)
    field(:isp_s, :number, min: 0, required: true)
    field(:mass_flow_kg_s, :number, min: 0, required: true)
    field(:axis_body, vector(3), required: true)
  end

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

    field :epoch, :object, required: true do
      field(:seconds, :integer, required: true)
      field(:femtoseconds, :integer, required: true, min: 0, max: 999_999_999_999_999)
      field(:scale, :string, required: true)
    end

    field(:frame, :string, required: true)
    field(:mass_before_kg, :number, required: true, min: 0)
    field(:mass_after_kg, :number, required: true, min: 0)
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

    engine = plan["engine"]

    errors =
      if engine &&
           !Orbital.Propulsion.consistent_point?(
             engine["thrust_n"],
             engine["isp_s"],
             engine["mass_flow_kg_s"],
             engine["axis_body"]
           ) do
        [issue(path <> ".engine", "inconsistent fixed operating point") | residual_errors]
      else
        residual_errors
      end

    Enum.reduce(totals, errors, fn {field, component}, issues ->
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
