defmodule Orbital.Components.Binding.Pin do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields
  field :id, Fields.record_id(), required: true
  field :binding_revision, Fields.text(), required: true
  field :sha256, Fields.sha(), required: true
end

defmodule Orbital.Components.Binding.Parameter do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields
  field :fact, Fields.stem(), required: true
  field :statistic, enum(~w(value min typ max)), required: true
  field :unit, enum(Fields.units()), required: true
end

defmodule Orbital.Components.Binding do
  @moduledoc "Independently versioned selection of numeric facts for one behaviour model."
  use Orbital.Artifact.Spec,
    contract: "component_binding.v1",
    family: "component_binding",
    version: 1,
    closed: true,
    json_boundary: true

  alias Orbital.Components.Fields
  schema_contract_field()
  field :id, Fields.record_id(), required: true
  field :binding_revision, Fields.text(), required: true

  field :component, :object, required: true, closed: true do
    field :id, Fields.record_id(), required: true
    field :record_revision, Fields.text(), required: true
    field :sha256, Fields.sha(), required: true
  end

  field :model, :object, required: true, closed: true do
    field :id, Fields.text(), required: true
    field :variant, Fields.text(), required: true
  end

  field :parameters, map_of(nested(__MODULE__.Parameter), key_pattern: Fields.stem_pattern()),
    required: true,
    schema: %{"minProperties" => 1}

  def digest(binding), do: Orbital.Artifact.Encoding.content_digest(binding)

  def semantic_checks(%{"parameters" => parameters}, path) when map_size(parameters) == 0,
    do: [issue("#{path}.parameters", "at least one parameter is required")]

  def semantic_checks(_, _), do: []
end
