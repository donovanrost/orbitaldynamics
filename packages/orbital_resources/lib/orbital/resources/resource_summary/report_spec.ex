defmodule Orbital.Resources.ResourceSummary.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "resource_summary.v1",
    family: "resource_summary",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field(:spacecraft_id, :stable_id, required: true)
  field(:mode, :string)
  field(:fuel_margin, :number, min: 0.0, max: 1.0)
  field(:power_margin, :number, min: 0.0, max: 1.0)
  field(:battery_capacity_wh, :number, min: 0.0)
  field(:battery_energy_used_wh, :number, min: 0.0)
  field(:battery_energy_generated_wh, :number, min: 0.0)
  field(:battery_state_of_charge, :number, min: 0.0, max: 1.0)
  field(:thermal_margin_c, :number)
  field(:storage_capacity_mb, :number, min: 0.0)
  field(:storage_used_mb, :number, min: 0.0)
  field(:storage_margin, :number, min: 0.0, max: 1.0)
  field(:downlink_capacity_mb, :number, min: 0.0)
  field(:downlink_margin, :number, min: 0.0, max: 1.0)
  field(:spacecraft_available, :boolean)
  field(:source_quality, :string)
  field(:trust_boundary, :string)
  field(:suppressed_activity_types, list_of(:string))
  field(:incompatible_activity_types, list_of(:string))
  field(:payload_available, :boolean)
  field(:antenna_available, :boolean)
  field(:degraded, :boolean)
  field(:assumptions, :map, schema: %{"additionalProperties" => true})
  field(:provenance, :map, schema: %{"additionalProperties" => true})

  # Bridge (SPEC_GUIDE "Bridging"): the cross-field checks still live in the hand-written
  # validator. Primitive field checks are derived above and run first, so this only runs on
  # artifacts that pass them.
  def semantic_checks(artifact, path),
    do: Orbital.Resources.ResourceSummary.ReportSpec.Checks.validate([], path, artifact)
end
