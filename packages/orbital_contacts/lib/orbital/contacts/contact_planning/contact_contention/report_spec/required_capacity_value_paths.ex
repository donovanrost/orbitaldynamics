defmodule Orbital.Contacts.ContactPlanning.ContactContention.ReportSpec.RequiredCapacityValuePaths do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field(:unit, enum(["fraction", "percent"]), required: true)
  field(:path, list_of(:string), required: true)
end
