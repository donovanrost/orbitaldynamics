defmodule Orbital.Components.Design.Pin do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.Fields
  field :id, Fields.record_id(), required: true
  field :binding_revision, Fields.text(), required: true
  field :sha256, Fields.sha(), required: true
end

defmodule Orbital.Components.Design.Mount do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :axis_body, vector(3)
  field :normal_body, vector(3)
end

defmodule Orbital.Components.Design.Instance do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{Design, Fields}
  field :id, Fields.stem(), required: true

  field :component, :object, required: true, closed: true do
    field :id, Fields.record_id(), required: true
    field :record_revision, Fields.text(), required: true
  end

  field :bindings, list_of(nested(Design.Pin), min: 1), required: true
  field :quantity, integer(min: 1), required: true
  field :mounting, list_of(nested(Design.Mount))
end

defmodule Orbital.Components.Design.Parameter do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{Fields, Source}
  field :value, :json_term, required: true
  field :unit, enum(Fields.units())
  field :source, Source.type(), required: true

  def semantic_checks(%{"value" => value} = p, path) when is_number(value) do
    if Map.has_key?(p, "unit"),
      do: [],
      else: [issue("#{path}.unit", "numeric parameter requires a unit")]
  end

  def semantic_checks(_, _), do: []
end

defmodule Orbital.Components.Design do
  @moduledoc "A versioned assembly of pinned catalog bindings and sourced operating inputs."
  use Orbital.Artifact.Spec,
    contract: "spacecraft_design.v1",
    family: "spacecraft_design",
    version: 1,
    closed: true,
    json_boundary: true

  alias Orbital.Components.{Binding, Fields}
  schema_contract_field()
  field :id, Fields.record_id(), required: true
  field :design_revision, Fields.text(), required: true
  field :instances, list_of(nested(__MODULE__.Instance)), required: true

  field :parameters, map_of(nested(__MODULE__.Parameter), key_pattern: Fields.stem_pattern()),
    required: true

  def semantic_checks(design, path) do
    instances = design["instances"]

    bindings =
      for {instance, index} <- Enum.with_index(instances),
          do: {instance["bindings"], "#{path}.instances[#{index}].bindings"}

    for {items, field} <- [{instances, "#{path}.instances"} | bindings],
        length(Enum.uniq_by(items, & &1["id"])) != length(items),
        do: issue(field, "duplicate id")
  end

  @doc "Resolve each binding against its exact component revision and content digest."
  def resolve(design, snapshot) do
    with [] <- issues(design) do
      results =
        for {instance, i} <- Enum.with_index(design["instances"]),
            {pin, j} <- Enum.with_index(instance["bindings"]) do
          path = "$.instances[#{i}].bindings[#{j}]"
          binding_key = {pin["id"], pin["binding_revision"]}
          binding = snapshot.bindings[binding_key]
          component = instance["component"]
          record_key = {component["id"], component["record_revision"]}
          record = snapshot.records[record_key]

          with true <-
                 is_map(binding) and binding["id"] == pin["id"] and
                   binding["binding_revision"] == pin["binding_revision"] and
                   Binding.digest(binding) == pin["sha256"],
               true <-
                 is_map(record) and is_map(binding["component"]) and
                   Map.take(binding["component"], ~w(id record_revision)) == component,
               {:ok, values} <- Orbital.Components.resolve(binding, record) do
            {:ok,
             %{
               instance: instance,
               index: i,
               path: path,
               binding: binding,
               binding_key: binding_key,
               record_key: record_key,
               pin: pin,
               values: values
             }}
          else
            false ->
              {:error, [issue(path, "binding or component pin mismatch")]}

            {:error, errors} ->
              {:error,
               Enum.map(
                 errors,
                 &Map.update!(&1, "path", fn suffix ->
                   path <> String.trim_leading(suffix, "$")
                 end)
               )}
          end
        end

      case for {:error, errors} <- results, e <- errors, do: e do
        [] -> {:ok, for({:ok, entry} <- results, do: entry)}
        errors -> {:error, errors}
      end
    else
      errors -> {:error, errors}
    end
  end
end
