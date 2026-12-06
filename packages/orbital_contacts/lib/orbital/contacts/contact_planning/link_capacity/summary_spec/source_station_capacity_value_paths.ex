defmodule Orbital.Contacts.ContactPlanning.LinkCapacity.SummarySpec.SourceStationCapacityValuePaths do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field(:unit, enum(["fraction", "percent"]), required: true)
  field(:path, list_of(:string), required: true)
end
