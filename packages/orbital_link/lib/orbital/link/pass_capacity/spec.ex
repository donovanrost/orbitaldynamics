defmodule Orbital.Link.PassCapacity.Spec do
  @moduledoc false
  use Orbital.Artifact.Spec,
    contract: "downlink_pass_capacity.v1",
    family: "downlink_pass_capacity",
    version: 1,
    closed: true,
    nested_contracts: []

  schema_contract_field()
  field(:id, :stable_id, required: true)
  field(:model, :string, const: "fixed_clock_max_supported_bits", required: true)
  field(:status, enum(["supported", "no_usable_interval"]), required: true)

  field :contact_binding, :object, required: true, closed: true do
    field(:contact_id, :stable_id, required: true)
    field(:spacecraft_id, :stable_id, required: true)
    field(:ground_station_id, :stable_id, required: true)
    field(:direction, :string, required: true, const: "downlink")
    field(:mode, :string, required: true, const: "fixed_single_carrier")
    field(:starts_at_s, :number, required: true, min: 0)
    field(:ends_at_s, :number, required: true, min: 0)
    field(:duration_s, :number, required: true, min: 0)
    field(:source_window_id, :stable_id, required: true)
    field(:source_window_revision, :string, required: true, min: 1)
  end

  field :configuration, :object, required: true, closed: true do
    field(:spacecraft, :object, required: true)
    field(:ground, :object, required: true)
    field(:frequency_hz, :number, required: true, min: 0)
    field(:transmit_power_w, :number, required: true, min: 0)
    field(:line_loss_db, :number, required: true, min: 0)
    field(:allocated_bandwidth_hz, :number, required: true, min: 0)
    field(:noise, :object, required: true)
    field(:atmosphere, :object)
    field(:transmission, :object, required: true)

    field :policy, :object, required: true, closed: true do
      field(:required_margin_db, :number, required: true, min: 0)
      field(:minimum_elevation_deg, :number, required: true, min: 0, max: 90)
      field(:acquisition_s, :number, required: true, min: 0)
      field(:acquisition_source, :string, required: true, min: 1)
    end
  end

  field :geometry_source, :object, required: true do
    field(:state, :string, required: true, min: 1)
    field(:station, :string, required: true, min: 1)
    field(:attitude, :string, required: true, min: 1)
  end

  field :controls, :object, required: true do
    field(:time_tolerance_s, :number, required: true)
    field(:max_step_s, :number, required: true)
  end

  field(:symbol_rate_sps, :number, required: true, min: 0)
  field(:supported_bits, :number, required: true, min: 0)
  field(:evaluation_count, :integer, required: true, min: 2)
  field(:elevation_dwell_s, list_of(:number), required: true)
  field(:observed_margin_db, :object, required: true)
  field(:assumptions, list_of(:string), required: true)

  field :segments, list_of(:object), required: true do
    field(:closure_start_s, :number, required: true)
    field(:starts_at_s, :number, required: true)
    field(:ends_at_s, :number, required: true)
    field(:symbol_rate_sps, :number, required: true)
    field(:information_rate_bps, :number, required: true)
  end

  def semantic_checks(a, path) do
    case Orbital.Link.PassCapacity.check_evidence(a) do
      :ok -> []
      {:error, reason} -> [issue(path, reason)]
    end
  end
end
