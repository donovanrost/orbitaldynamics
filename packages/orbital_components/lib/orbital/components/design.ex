defmodule Orbital.Components.Design.Joint do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :axis_body, vector(3), required: true
  field :initial_deg, :number, required: true
  field :park_deg, :number, required: true
end

defmodule Orbital.Components.Design.Mount do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :axis_body, vector(3)
  field :normal_body, vector(3)
  field :drive, Orbital.Components.Fields.stem()
  field :joints, list_of(nested(Orbital.Components.Design.Joint), min: 1, max: 2)
end

defmodule Orbital.Components.Design.Instance do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{Binding, Design, Fields}
  field :id, Fields.stem(), required: true

  field :component, :object, required: true, closed: true do
    field :id, Fields.record_id(), required: true
    field :record_revision, Fields.text(), required: true
  end

  field :bindings, list_of(nested(Binding.Pin), min: 1), required: true
  field :maturity, Fields.stem(), required: true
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
  @moduledoc "A versioned assembly of pinned catalog bindings, hardware configuration and dry-mass assumptions."
  use Orbital.Artifact.Spec,
    contract: "spacecraft_design.v2",
    family: "spacecraft_design",
    version: 2,
    closed: true,
    json_boundary: true

  alias Orbital.Components.{Binding, Fields}
  schema_contract_field()
  field :id, Fields.record_id(), required: true
  field :design_revision, Fields.text(), required: true
  field :instances, list_of(nested(__MODULE__.Instance)), required: true

  field :mass, nested(Orbital.Components.Mass.Policy), required: true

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
        design["instances"]
        |> Enum.with_index()
        |> Enum.flat_map(fn {instance, i} ->
          component = instance["component"]
          record_key = {component["id"], component["record_revision"]}
          record = snapshot.records[record_key]

          checked =
            case record && Orbital.Components.Record.issues(record) do
              [] -> {:ok, Orbital.Components.Record.digest(record)}
              nil -> :missing
              errors -> {:error, errors}
            end

          for {pin, j} <- Enum.with_index(instance["bindings"]) do
            path = "$.instances[#{i}].bindings[#{j}]"
            key = {pin["id"], pin["binding_revision"]}
            binding = snapshot.bindings[key]

            with true <-
                   is_map(binding) and binding["id"] == pin["id"] and
                     binding["binding_revision"] == pin["binding_revision"] and
                     Binding.digest(binding) == pin["sha256"],
                 true <-
                   is_map(binding["component"]) and
                     Map.take(binding["component"], ~w(id record_revision)) == component,
                 {:ok, digest} <- checked,
                 [] <- Binding.issues(binding),
                 {:ok, values} <- Orbital.Components.resolve_validated(binding, record, digest) do
              {:ok,
               %{
                 instance: instance,
                 index: i,
                 path: path,
                 binding: binding,
                 binding_key: key,
                 record_key: record_key,
                 pin: pin,
                 values: values
               }}
            else
              mismatch when mismatch in [false, :missing] ->
                {:error, [issue(path, "binding or component pin mismatch")]}

              {:error, errors} ->
                located(errors, path)

              errors when is_list(errors) ->
                located(errors, path)
            end
          end
        end)

      case for {:error, errors} <- results, e <- errors, do: e do
        [] -> {:ok, for({:ok, entry} <- results, do: entry)}
        errors -> {:error, errors}
      end
    else
      errors -> {:error, errors}
    end
  end

  defp located(errors, path),
    do:
      {:error,
       Enum.map(
         errors,
         &Map.update!(&1, "path", fn suffix -> path <> String.trim_leading(suffix, "$") end)
       )}
end
