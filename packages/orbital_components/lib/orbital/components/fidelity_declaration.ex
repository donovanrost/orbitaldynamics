defmodule Orbital.Components.FidelityDeclaration.Parameter do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields
  field :unit, enum(Fields.units()), required: true
  field :required, :boolean, required: true
  field :property, Fields.stem(), required: true
  field :description, Fields.text(), required: true
end

defmodule Orbital.Components.FidelityDeclaration.Effect do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields
  field :id, Fields.stem(), required: true
  field :description, Fields.text(), required: true
  field :properties, list_of(Fields.stem()), required: true
  field :properties_except, list_of(Fields.stem(), min: 1)
  field :conditions, list_of(Fields.stem()), required: true
end

defmodule Orbital.Components.FidelityDeclaration do
  @moduledoc "Binding inputs and representational limits declared by one behaviour model variant."
  use Orbital.Artifact.Spec,
    contract: "model_fidelity_declaration.v1",
    family: "model_fidelity_declaration",
    version: 1,
    closed: true,
    json_boundary: true

  alias Orbital.Components.Fields
  schema_contract_field()

  field :model, :object, required: true, closed: true do
    field :id, Fields.text(), required: true
    field :variant, Fields.text(), required: true
  end

  field :component_kinds, one_of([enum(["any"]), list_of(Fields.stem(), min: 1)]), required: true

  field :binding_parameters,
        map_of(nested(__MODULE__.Parameter), key_pattern: Fields.stem_pattern()), required: true

  field :named_parameter_unit, enum(Fields.units())
  field :not_represented, list_of(nested(__MODULE__.Effect)), required: true
  field :out_of_scope, list_of(nested(__MODULE__.Effect)), required: true
  field :validation_record, Fields.text()

  def semantic_checks(d, path) do
    ids = Enum.map(d["not_represented"] ++ d["out_of_scope"], & &1["id"])
    if ids == Enum.uniq(ids), do: [], else: [issue(path, "duplicate effect id")]
  end

  @doc "Resolve named state slots alongside any fixed slots in a model declaration."
  def parameters(%{"named_parameter_unit" => unit} = d, binding) do
    named = Map.new(binding["parameters"], fn {name, _} -> {name, %{"unit" => unit}} end)
    Map.merge(named, d["binding_parameters"])
  end

  def parameters(d, _), do: d["binding_parameters"]

  @doc "Check model compatibility after the generic resolver has verified the binding and record."
  def selection_issues(nil, _, _, path), do: [issue(path, "unsupported model or variant")]

  def selection_issues(d, binding, kind, path) do
    parameters = parameters(d, binding)
    selected = binding["parameters"]

    kinds =
      if d["component_kinds"] == "any" or kind in d["component_kinds"],
        do: [],
        else: [issue(path, "unsupported component kind")]

    missing =
      for {name, %{"required" => true}} <- parameters,
          not Map.has_key?(selected, name),
          do: issue(path, "missing bound parameter #{name}")

    extra =
      for {name, s} <- selected,
          parameters[name]["unit"] != s["unit"],
          do: issue(path, "unsupported parameter or incorrect unit for #{name}")

    kinds ++ missing ++ extra
  end
end
