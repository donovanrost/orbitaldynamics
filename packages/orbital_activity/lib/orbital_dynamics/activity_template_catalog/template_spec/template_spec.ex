defmodule OrbitalDynamics.ActivityTemplateCatalog.TemplateSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "activity_template.v1",
    family: "activity_template",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field(:id, :stable_id, required: true)

  field(
    :activity_type,
    enum({OrbitalDynamics.Timeline.Model, :capabilities, [], :supported_activity_types}),
    required: true
  )

  field(:template_version, :integer, required: true, min: 1)
  field(:validation_level, :string, required: true, const: "artifact_contract")
  field(:known_limits, list_of(:string), required: true)
  field(:display_name, :string)
  field(:description, :string)
  field(:required_fields, list_of(:string))
  field(:optional_fields, list_of(:string))
  field(:default_fields, :map, schema: %{"additionalProperties" => true})
  field(:field_count, :integer, min: 0)
  field(:required_field_count, :integer, min: 0)
  field(:optional_field_count, :integer, min: 0)

  field :lifecycle_defaults, :object do
    field(:allow_overlap, :boolean)

    field(
      :approval_status,
      enum({OrbitalDynamics.Timeline.Model, :capabilities, [], :approval_statuses})
    )

    field(:locked, :boolean)
    field(:status, enum({OrbitalDynamics.Timeline.Model, :capabilities, [], :activity_statuses}))
  end

  field :operational_hints, :object do
    field(:cooldown_duration_s, :number, min: 0.0)
    field(:setup_duration_s, :number, min: 0.0)
    field(:telemetry_confirmation_required, :boolean)
    field(:telemetry_confirmation_status, :string)
  end

  field :subsystem_state_hints, :object do
    field :produced_states, list_of(:object) do
      field(:subsystem, :string, required: true)
      field(:state, :string, required: true)
      field(:blocking, :boolean)
      field(:reason, :string)
    end

    field :required_states, list_of(:object) do
      field(:subsystem, :string, required: true)
      field(:state, :string, required: true)
      field(:blocking, :boolean)
      field(:reason, :string)
    end
  end

  field :resource_hints, :object do
    field(:battery_energy_generated_wh, :number, min: 0.0)
    field(:battery_energy_used_wh, :number, min: 0.0)
    field(:downlink_margin, :number)
    field(:estimated_data_volume_mb, :number, min: 0.0)
    field(:estimated_downlink_mb, :number, min: 0.0)
    field(:fuel_margin, :number)
    field(:incompatible_activity_types, list_of(:string))
    field(:power_margin, :number)
    field(:requires_antenna, :boolean)
    field(:requires_contact, :boolean)
    field(:requires_payload, :boolean)
    field(:storage_margin, :number)
    field(:suppressed_activity_types, list_of(:string))
    field(:thermal_margin_c, :number)
    field(:uses_fuel, :boolean)
    field(:uses_power, :boolean)
    field(:uses_storage, :boolean)
  end

  field :precondition_hints, list_of(:object) do
    field(
      :precondition_type,
      enum({OrbitalDynamics.Timeline.Model, :capabilities, [], :activity_precondition_types}),
      required: true
    )

    field(:blocking, :boolean)
    field(:field, :string)
    field(:reason, :string)

    field(
      :status,
      enum({OrbitalDynamics.Timeline.Model, :capabilities, [], :activity_precondition_statuses})
    )

    field(:value, :json_term)
  end

  field(:assumptions, :map, schema: %{"additionalProperties" => true})

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.ActivityTemplateCatalog.ContractChecks.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Timeline.Model.capabilities()
      )
end
