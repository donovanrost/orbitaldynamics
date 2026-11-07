defmodule OrbitalWorkbench.Catalog.Kind do
  @moduledoc """
  A kind of spacecraft component (battery, reaction wheel, …).

  A kind declares its datasheet fields and which library model they feed. Fields marked
  `"used" => false` are recorded from datasheets but ignored by the current planning model, so
  the UI can say exactly what a named part's model does not capture. How parts of each kind
  become library model parameters lives in `OrbitalWorkbench.Catalog.Assembly`.

  A field is `%{"id", "label", "unit", "min", "max", "used", "help"}`; values are stored in the
  field's unit.
  """

  @callback id() :: String.t()
  @callback label() :: String.t()
  @callback group() :: String.t()
  @callback fields() :: [map()]
  @callback model() :: map()
  @doc "Placement a part of this kind needs in a design, e.g. %{\"axis\" => [1, 0, 0]}; nil when none."
  @callback default_placement() :: map() | nil

  @kinds [
    OrbitalWorkbench.Catalog.Kinds.Battery,
    OrbitalWorkbench.Catalog.Kinds.SolarPanel,
    OrbitalWorkbench.Catalog.Kinds.ReactionWheel,
    OrbitalWorkbench.Catalog.Kinds.IlluminationMirror,
    OrbitalWorkbench.Catalog.Kinds.ImagingCamera
  ]

  def all, do: @kinds
  def ids, do: Enum.map(@kinds, & &1.id())
  def fetch(id), do: Enum.find(@kinds, &(&1.id() == id))

  def describe(kind) do
    %{
      "id" => kind.id(),
      "label" => kind.label(),
      "group" => kind.group(),
      "fields" => kind.fields(),
      "model" => kind.model(),
      "default_placement" => kind.default_placement()
    }
  end

  @doc "Numeric value of a field, or nil when the datasheet does not give it."
  def value(%{datasheet: sheet}, field), do: get_in(sheet || %{}, [field, "value"])

  @doc "Changeset validation: every given value is a number inside its field's bounds."
  def validate(kind_id, sheet) when is_map(sheet) do
    case fetch(kind_id) do
      nil ->
        []

      kind ->
        fields = Map.new(kind.fields(), &{&1["id"], &1})

        Enum.flat_map(sheet, fn {id, entry} ->
          field = fields[id]
          value = is_map(entry) && entry["value"]

          cond do
            field == nil ->
              [datasheet: "#{id} is not a #{kind.label()} field"]

            value in [nil, false] ->
              []

            not is_number(value) ->
              [datasheet: "#{field["label"]} must be a number"]

            value < field["min"] or value > field["max"] ->
              [
                datasheet:
                  "#{field["label"]} must be between #{field["min"]} and #{field["max"]} #{field["unit"]}"
              ]

            true ->
              []
          end
        end)
    end
  end

  def validate(_, _), do: [datasheet: "must be a map of field values"]

  @doc "Builds a field spec."
  def field(id, label, unit, min, max, opts \\ []) do
    %{
      "id" => id,
      "label" => label,
      "unit" => unit,
      "min" => min,
      "max" => max,
      "used" => Keyword.get(opts, :used, true),
      "help" => opts[:help]
    }
  end
end
