defmodule Orbital.DataStorage.Budget.AssetSpec do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true

  field(:coverage, enum(~w(supported indeterminate)), required: true)
  field(:reasons, list_of(:string))
  field(:starts_at_s, :number)
  field(:ends_at_s, :number)
  field(:capacity_bit, :number, min: 0)
  field(:max_write_bit_s, :number, min: 0)
  field(:max_read_bit_s, :number, min: 0)

  field :initial_lots, list_of(:object) do
    field(:volume_bit, :number, min: 0, required: true)
    field(:generated_at_s, :number, nullable: true, required: true)
  end

  field :contacts, list_of(:object) do
    field(:contact_id, :stable_id, required: true)
    field(:capacity_kind, enum(~w(pass_capacity point_budget declared_rate)), required: true)
    field(:capacity_id, :stable_id, nullable: true)
  end

  field :ledger, list_of(:object) do
    field(:timing, enum(~w(instant interval)), required: true)
    field(:kind, enum(~w(offer generation)), required: true)
    field(:evidence, :string, required: true)
    field(:starts_at_s, :number, required: true)
    field(:ends_at_s, :number, required: true)
    field(:amount, :number, min: 0, required: true)
    field(:source_kind, enum(~w(product continuous)))
    field(:source_id, :string)
    field(:contact_id, :stable_id)
    field(:playback_cap, :number, min: 0)
  end
end
