defmodule Orbital.ManeuverDesign.StationKeepingSpec do
  @moduledoc "Contract for a multi-cycle station-keeping plan."
  use Orbital.Artifact.Spec,
    contract: "station_keeping_plan.v1",
    family: "station_keeping_plan",
    version: 1,
    nested_contracts: []

  alias Orbital.Artifact.PrimitiveValidation, as: Validation

  schema_contract_field()
  field(:problem_fingerprint, :string, required: true)

  field :engine, :object, required: true do
    field(:system_digest, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256())
    field(:mode, :string, required: true)
    field(:thrust_n, :number, min: 0, required: true)
    field(:isp_s, :number, min: 0, required: true)
    field(:mass_flow_kg_s, :number, min: 0, required: true)
    field(:axis_body, vector(3), required: true)
  end

  field(:excursions, list_of(:map), required: true)
  field(:segments, list_of(:map), required: true)
  field(:provenance, :map, required: true)
  field(:failure, :map)
  field(:policy, :string, required: true)
  field(:termination, :string, required: true)
  field(:elapsed_s, :number, min: 0, required: true)
  field(:cycles, list_of(:map), required: true)
  field(:delta_v_km_s_by_axis, :map, required: true)
  field(:delta_v_m_s_per_year_by_axis, :map, required: true)

  field :burns, list_of(:object), required: true do
    field(:type, :string, required: true, const: "impulsive_burn")
    field(:id, :string, required: true)
    field(:delta_v_km_s, vector(3), required: true)
    field(:isp_s, :number, min: 0, required: true)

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

  field(:total_delta_v_km_s, :number, required: true, min: 0)
  field(:propellant_used_kg, :number, required: true, min: 0)

  def semantic_checks(plan, path) do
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
        [issue(path <> ".engine", "inconsistent fixed operating point")]
      else
        []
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
