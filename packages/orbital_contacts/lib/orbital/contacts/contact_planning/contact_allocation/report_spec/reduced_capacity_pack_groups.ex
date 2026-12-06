defmodule Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.ReducedCapacityPackGroups do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:capacity_packed_contact_ids, list_of(:stable_id))

  field :capacity_requirement_rows, list_of(:object) do
    field(:contact_id, :stable_id, required: true)
    field(:required_capacity_fraction, :number, required: true, min: 0.0, max: 1.0)
    field(:required_capacity_fraction_source, :string, required: true)
    field(:allocation_reason, :string)
    field(:allocation_status, :string)
    field(:capacity_pack_status, :string)
  end

  field(:contention_group_id, :stable_id)
  field(:default_required_capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:deferred_contact_ids, list_of(:stable_id))
  field(:ground_station_id, :stable_id)
  field(:input_contact_ids, list_of(:stable_id))
  field(:pack_status, :string)
  field(:selected_contact_ids, list_of(:stable_id))

  field(
    :source_contention_recommendation,
    nested(
      Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.SourceContentionRecommendation
    )
  )

  field(:unused_capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:used_capacity_fraction, :number, min: 0.0, max: 1.0)
end
