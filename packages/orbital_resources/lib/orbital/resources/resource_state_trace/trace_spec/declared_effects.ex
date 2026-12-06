defmodule Orbital.Resources.ResourceStateTrace.TraceSpec.DeclaredEffects do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:status, enum(["applied", "ignored"]), required: true)
  field(:ignored_reason, :string, required: true, nullable: true)
  field(:energy_consumed_wh, :number, required: true, min: 0.0)
  field(:energy_generated_wh, :number, required: true, min: 0.0)
  field(:data_stored_mb, :number, required: true, min: 0.0)
  field(:data_removed_mb, :number, required: true, min: 0.0)
  field(:battery_delta_wh, :number, required: true)
  field(:recorder_delta_mb, :number, required: true)
end
