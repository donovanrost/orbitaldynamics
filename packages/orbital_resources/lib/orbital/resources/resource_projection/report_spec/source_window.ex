defmodule Orbital.Resources.ResourceProjection.ReportSpec.SourceWindow do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:confidence, :string)
  field(:duration_s, :number)
  field(:ends_at_s, :number)
  field(:event_detector, :string)
  field(:event_time_tolerance_s, :number)
  field(:event_timing_policy, :string)
  field(:ground_station_id, :stable_id)
  field(:id, :stable_id)
  field(:max_elevation_deg, :number)
  field(:max_sample_step_s, :number)
  field(:minimum_elevation_deg, :number)
  field(:scenario_id, :stable_id)
  field(:starts_at_s, :number)
  field(:target_id, :stable_id)
  field(:type, :string)
end
