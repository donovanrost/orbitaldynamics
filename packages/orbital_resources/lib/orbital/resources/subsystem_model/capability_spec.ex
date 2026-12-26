defmodule Orbital.Resources.SubsystemModel.CapabilitySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "subsystem_model_capability.v1",
    family: "subsystem_model_capability",
    version: 1,
    nested_contracts: [],
    schema_keywords: [
      {"allOf",
       [
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "subsystem.power.battery.energy_storage.planning_grade",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "selected_activity_sequence_only",
                   "declared_energy_hints_only",
                   "no_continuous_power_bus_or_thermal_coupling",
                   "no_battery_degradation_or_charge_dynamics"
                 ]
               }
             }
           }
         },
         %{
           "if" => %{
             "properties" => %{
               "id" => %{
                 "const" => "subsystem.data_recorder.storage_buffer.planning_grade",
                 "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                 "type" => "string"
               }
             }
           },
           "then" => %{
             "properties" => %{
               "known_limits" => %{
                 "const" => [
                   "selected_activity_sequence_only",
                   "declared_data_volume_hints_only",
                   "storage_limited_downlink_arithmetic_only",
                   "no_partition_priority_deletion_or_latency_model"
                 ]
               }
             }
           }
         }
       ]}
    ]

  field(:id, :stable_id, required: true)
  schema_contract_field()
  field(:subsystem, :string, required: true)
  field(:model, :string, required: true)
  field(:source, :string, required: true)
  field(:fidelity_tier, :string, required: true)

  field(:validation_level, enum({Orbital.Resources.SubsystemModel, :validation_levels, []}),
    required: true
  )

  field(:applicability, :map, required: true, schema: %{"additionalProperties" => true})
  field(:state_variables, list_of(:string), required: true)
  field(:activity_effects, :map, required: true, schema: %{"additionalProperties" => true})
  field(:parameters, :map, required: true, schema: %{"additionalProperties" => true})
  field(:known_limits, list_of(:string), required: true)
  field(:provenance, :map, schema: %{"additionalProperties" => true})
  # The declared known limits of the built-in capability ids (see also the `allOf` conditions
  # above, which advertise them in the exported schema).
  def semantic_checks(record, path) do
    if Orbital.Resources.SubsystemModel.known_limits_drift?(record),
      do: [issue("#{path}.known_limits", "must match SubsystemModel.capabilities known limits")],
      else: []
  end
end
