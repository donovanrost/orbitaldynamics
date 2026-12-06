defmodule Orbital.Resources.ResourceStateTrace.TraceSpec.InitialState do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:at_s, :number, required: true)
  field(:battery_capacity_wh, :number, required: true, schema: %{"exclusiveMinimum" => 0.0})
  field(:battery_energy_remaining_wh, :number, required: true, min: 0.0)
  field(:battery_state_of_charge, :number, required: true, min: 0.0, max: 1.0)
  field(:recorder_capacity_mb, :number, required: true, schema: %{"exclusiveMinimum" => 0.0})
  field(:recorder_fill_fraction, :number, required: true, min: 0.0, max: 1.0)
  field(:recorder_remaining_mb, :number, required: true, min: 0.0)
  field(:recorder_used_mb, :number, required: true, min: 0.0)
end
