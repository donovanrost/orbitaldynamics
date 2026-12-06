defmodule Orbital.Activity.Facets do
  @moduledoc """
  Field table and engine for the optional activity facets.

  An `Orbital.Activity` is a small core (identity, interval, lifecycle,
  dependencies, provenance) plus five facet structs. Every facet field is declared
  once, here, as `name: {kind, options}`; the facet structs, their validation, the
  flat-map codec and the compatibility accessors are all derived from this table.

  Kinds: `:number`, `:non_neg_number`, `:non_neg_integer`, `:unit_interval`,
  `:boolean`, `:scalar`, `:number_or_scalar`, `:identifier`, `:stable_id`, `:map`,
  and the list kinds `:id_list`, `:scalar_list`, `:map_list`, `:non_neg_number_list`
  (default `[]`).

  Options: `aliases:` further input names accepted when decoding a map, in precedence
  order; `synonyms:` the subset of aliases that used to be separate struct fields
  (collapsed into the canonical name, still accepted by constructor
  option lists and the JSON codec); `noun:` wording for list errors; `nested:` read the value from a
  nested map when the flat key is absent; `named: true` puts the field name in coercion errors.
  """

  alias Orbital.Activity.{CollectionInput, IdentifierInput, ScalarInput}

  @table Orbital.Activity.FacetTable.table()

  @facets Keyword.keys(@table)
  @list_kinds [:id_list, :scalar_list, :map_list, :non_neg_number_list]
  @modules %{
    contact: Orbital.Activity.Contact,
    link: Orbital.Activity.Link,
    resource: Orbital.Activity.Resource,
    observation: Orbital.Activity.Observation,
    thermal_pointing: Orbital.Activity.ThermalPointing
  }
  @index (for {facet, fields} <- @table,
              {name, {_kind, opts}} <- fields,
              key <- [name | Keyword.get(opts, :synonyms, [])],
              into: %{} do
            {key, {facet, name}}
          end)

  @doc "Facet keys on the `Activity` struct, in declaration order."
  def facets, do: @facets

  @doc "The struct module of a facet."
  def module(facet), do: Map.fetch!(@modules, facet)

  @doc "Canonical field names of a facet."
  def fields(facet), do: @table |> Keyword.fetch!(facet) |> Keyword.keys()

  @doc "Struct defaults of a facet (`[]` for list kinds, `nil` otherwise)."
  defdelegate defaults(facet), to: Orbital.Activity.FacetTable

  @doc "Declared `{kind, options}` of a canonical field."
  def spec(facet, name), do: @table |> Keyword.fetch!(facet) |> Keyword.fetch!(name)

  @doc "Maps a flat field name (canonical or collapsed synonym) to `{facet, canonical}`."
  def locate(name), do: Map.get(@index, name)

  @flat_names for {_facet, fields} <- @table,
                  {name, {_kind, opts}} <- fields,
                  key <- [name | Keyword.get(opts, :synonyms, [])],
                  do: key

  @synonyms for {facet, fields} <- @table,
                {name, {_kind, opts}} <- fields,
                synonym <- Keyword.get(opts, :synonyms, []),
                do: {synonym, name, facet}

  @doc "Every flat wire name the codec accepts, canonical and synonym."
  def flat_names, do: @flat_names

  @doc "Collapsed synonym table as `{synonym, canonical}` pairs."
  def synonyms, do: @synonyms

  @doc """
  Input names a canonical field is read from when decoding a map: the field itself
  followed by its aliases, in precedence order.
  """
  def source_names(facet, name) do
    {_kind, opts} = spec(facet, name)
    [name | Keyword.get(opts, :aliases, [])]
  end

  @doc "Builds a validated facet struct from canonical (or synonym) keyword options."
  def build!(facet, opts) do
    values =
      for {name, {kind, field_opts}} <- Keyword.fetch!(@table, facet) do
        value = first_present(opts, [name | Keyword.get(field_opts, :synonyms, [])])
        {name, check!(kind, value, name, field_opts)}
      end

    struct!(module(facet), values)
  end

  @doc """
  Reads one facet's fields out of an atom- or string-keyed map, coercing each
  value (numeric strings, `"true"`, comma lists) and returning canonical options.
  """
  def decode!(facet, source) do
    for {name, {kind, field_opts}} <- Keyword.fetch!(@table, facet),
        {:ok, value} <- [present(source_value(source, name, field_opts))] do
      {name, coerce!(kind, value, name, field_opts)}
    end
  end

  @doc "Flat atom-keyed map of a facet's set fields (nil and empty lists omitted)."
  def to_flat(facet, %{} = struct) do
    for {name, {kind, _opts}} <- Keyword.fetch!(@table, facet),
        value <- [Map.fetch!(struct, name)],
        not is_nil(value),
        not (value == [] and kind in @list_kinds),
        into: %{},
        do: {name, value}
  end

  defp present(nil), do: :error
  defp present(value), do: {:ok, value}

  defp default(kind), do: Orbital.Activity.FacetTable.default(kind)

  defp first_present(opts, names), do: first_non_nil(names, &Keyword.get(opts, &1))

  defp first_non_nil(names, fun) do
    Enum.reduce_while(names, nil, fn name, nil ->
      case fun.(name) do
        nil -> {:cont, nil}
        value -> {:halt, value}
      end
    end)
  end

  defp source_value(source, name, field_opts) do
    names = [name | Keyword.get(field_opts, :aliases, [])]

    with nil <- first_non_nil(names, &map_field(source, &1)),
         {parent, keys} <- Keyword.get(field_opts, :nested),
         %{} = nested <- map_field(source, parent) do
      first_non_nil(keys, &map_field(nested, &1))
    else
      value -> value
    end
  end

  @doc false
  def map_field(map, key) when is_atom(key) do
    case Map.fetch(map, key) do
      {:ok, nil} -> Map.get(map, Atom.to_string(key))
      {:ok, value} -> value
      :error -> Map.get(map, Atom.to_string(key))
    end
  end

  # Validation of constructor options (values must already have the declared shape).
  defp check!(kind, nil, _name, _opts), do: default(kind)

  defp check!(:number, value, name, _opts),
    do: ensure!(ScalarInput.optional_number?(value), value, name, "nil or a number")

  defp check!(:non_neg_number, value, name, _opts),
    do:
      ensure!(
        ScalarInput.optional_non_negative_number?(value),
        value,
        name,
        "nil or a non-negative number"
      )

  defp check!(:non_neg_integer, value, name, _opts),
    do:
      ensure!(
        ScalarInput.optional_non_negative_integer?(value),
        value,
        name,
        "nil or a non-negative integer"
      )

  defp check!(:unit_interval, value, name, _opts),
    do:
      ensure!(
        ScalarInput.optional_unit_interval?(value),
        value,
        name,
        "nil or between 0.0 and 1.0"
      )

  defp check!(:boolean, value, name, _opts),
    do: ensure!(ScalarInput.optional_boolean?(value), value, name, "nil or a boolean")

  defp check!(:scalar, value, name, _opts),
    do: ensure!(ScalarInput.optional_scalar?(value), value, name, "nil, a string, or an atom")

  defp check!(:number_or_scalar, value, name, _opts),
    do:
      ensure!(
        ScalarInput.optional_number_or_scalar?(value),
        value,
        name,
        "nil, a number, a string, or an atom"
      )

  defp check!(:identifier, value, name, _opts),
    do:
      ensure!(not IdentifierInput.invalid_identifier?(value), value, name, "nil or an identifier")

  defp check!(:stable_id, value, name, _opts),
    do:
      ensure!(
        IdentifierInput.optional_stable_identifier?(value),
        value,
        name,
        "nil or a stable identifier"
      )

  defp check!(:map, value, name, _opts),
    do: ensure!(is_map(value), value, name, "nil or a map")

  defp check!(:id_list, value, name, opts),
    do: IdentifierInput.id_list_input!(value, name, Keyword.fetch!(opts, :noun))

  defp check!(:scalar_list, value, name, opts),
    do: CollectionInput.scalar_list_input!(value, name, Keyword.fetch!(opts, :noun))

  defp check!(:map_list, value, name, opts),
    do: CollectionInput.map_list_input!(value, name, Keyword.fetch!(opts, :noun))

  defp check!(:non_neg_number_list, value, name, _opts),
    do: CollectionInput.non_negative_number_list_input!(value, name)

  defp ensure!(true, value, _name, _expected), do: value

  defp ensure!(false, _value, name, expected),
    do: raise(ArgumentError, "#{name} must be #{expected}")

  # Coercion of map input (JSON-ish values) before validation.
  defp coerce!(:number, value, _name, _opts), do: ScalarInput.optional_number!(value)

  defp coerce!(:non_neg_number, value, name, _opts),
    do: ScalarInput.optional_non_negative_number!(value, name)

  defp coerce!(:non_neg_integer, value, name, _opts),
    do: ScalarInput.optional_non_negative_integer!(value, name)

  defp coerce!(:unit_interval, value, name, _opts),
    do: ScalarInput.optional_unit_interval!(value, name)

  defp coerce!(:boolean, value, name, opts) do
    if opts[:named],
      do: ScalarInput.optional_boolean!(value, name),
      else: ScalarInput.optional_boolean!(value)
  end

  defp coerce!(:scalar, value, name, opts) do
    if opts[:named],
      do: ScalarInput.optional_scalar!(value, name),
      else: ScalarInput.optional_scalar!(value)
  end

  defp coerce!(:number_or_scalar, value, _name, _opts),
    do: ScalarInput.optional_number_or_scalar!(value)

  defp coerce!(:identifier, value, _name, _opts), do: IdentifierInput.optional_identifier!(value)

  defp coerce!(:stable_id, value, name, _opts),
    do: IdentifierInput.optional_stable_identifier!(value, name)

  defp coerce!(:map, value, name, opts) do
    if opts[:named],
      do: CollectionInput.optional_map!(value, name),
      else: CollectionInput.optional_map!(value)
  end

  defp coerce!(kind, value, name, opts) when kind in @list_kinds,
    do: check!(kind, value, name, opts)
end
