defmodule Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.SourceContactCandidates do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:direction, :string)
  field(:ends_at_s, :number)
  field(:ground_station_id, :stable_id)
  field(:id, :stable_id)
  field(:scenario_id, :stable_id)
  field(:score, :number)
  field(:source_window_id, :stable_id)
  field(:spacecraft_id, :stable_id)
  field(:starts_at_s, :number)
  field(:type, :string)
end
