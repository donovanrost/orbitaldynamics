defmodule Orbital.Artifact.Spec.Types do
  @moduledoc """
  Type constructors for `Orbital.Artifact.Spec` declarations.

  `use Orbital.Artifact.Spec` imports this module. A type is plain data:

    * scalars: `:string`, `:stable_id`, `:integer`, `:number`, `:boolean`
    * free-form: `:map` (any object), `:list` (any array), `:json_term` (anything)
    * `:null`: JSON null (`nil` or `:null`), exported as `{"type": "null"}`; the alternative
      in `one_of([:null, nested(Spec)])`, which exports as `oneOf` (a nullable object with a
      `oneOf` schema instead of `"type": [t, "null"]`)
    * `enum(values)`: a string from a closed vocabulary
    * `list_of(type)`, `map_of(type)`, `vector(n)`, `one_of([type])`
    * `nested(SpecModule)`: an object described by another spec or fragment
    * `contract("name.v1")`: an object validated by another registered contract
    * `:object`: an inline object, completed by the `do` block of `field/4`

  Scalar constraints are passed as `min:`, `max:`, `pattern:`, either on the type
  (`integer(min: 0)`) or on the field (`field :count, :integer, min: 0`).

  A *vocabulary source* is a literal list, or `{module, function, args}` called when
  the schema or validator runs (never at compile time), or `{module, function, args,
  key}` which takes `key` out of the returned map. Atom values become strings.
  """

  @type t :: term()

  @doc "A string from a closed vocabulary (literal list or lazy source)."
  def enum(values, opts \\ []), do: {:enum, values, opts}

  @doc "A list whose items all have `type`. Options: `min:`, `max:` (item count)."
  def list_of(type, opts \\ []), do: {:list_of, type, opts}

  @doc "An object whose values all have `type`. Option `keys:` is a vocabulary for the keys; `key_pattern:` a regex every key must match."
  def map_of(type, opts \\ []), do: {:map_of, type, opts}

  @doc "A fixed-length list of numbers."
  def vector(length) when is_integer(length) and length > 0, do: {:vector, length, []}

  @doc "A value matching any one of `types`."
  def one_of(types) when is_list(types), do: {:one_of, types, []}

  @doc "An object described by another spec or fragment module."
  def nested(module) when is_atom(module), do: {:nested, module, []}

  @doc "An object validated by the registered contract `name` (resolved through `Orbital.Artifact.Catalog` at validation time)."
  def contract(name) when is_binary(name), do: {:contract, name, []}

  @doc "A string with constraints."
  def string(opts \\ []), do: {:string, opts}

  @doc "An integer with constraints."
  def integer(opts \\ []), do: {:integer, opts}

  @doc "A number with constraints."
  def number(opts \\ []), do: {:number, opts}

  @doc "Normalises shorthand atoms to `{kind, opts}`."
  def normalize(kind)
      when kind in [
             :string,
             :stable_id,
             :integer,
             :number,
             :boolean,
             :map,
             :list,
             :json_term,
             :null
           ],
      do: {kind, []}

  def normalize(:object), do: {:object, [], []}
  def normalize({:list_of, type, opts}), do: {:list_of, normalize(type), opts}
  def normalize({:map_of, type, opts}), do: {:map_of, normalize(type), opts}
  def normalize({:one_of, types, opts}), do: {:one_of, Enum.map(types, &normalize/1), opts}

  def normalize({kind, opts})
      when kind in [
             :string,
             :stable_id,
             :integer,
             :number,
             :boolean,
             :map,
             :list,
             :json_term,
             :null
           ] and
             is_list(opts),
      do: {kind, opts}

  def normalize({:enum, _values, _opts} = type), do: type
  def normalize({:vector, _n, _opts} = type), do: type
  def normalize({:nested, _module, _opts} = type), do: type
  def normalize({:contract, _name, _opts} = type), do: type
  def normalize({:object, _fields, _opts} = type), do: type
  def normalize(other), do: raise(ArgumentError, "unknown spec type: #{inspect(other)}")

  @doc "Replaces the `:object` placeholder in `type` with an object holding `fields`."
  def fill_object({:object, [], opts}, fields), do: {:object, fields, opts}
  def fill_object({:list_of, type, opts}, fields), do: {:list_of, fill_object(type, fields), opts}
  def fill_object({:map_of, type, opts}, fields), do: {:map_of, fill_object(type, fields), opts}
  def fill_object(type, _fields), do: type

  @doc "Merges field-level constraint options into the outermost type."
  def with_constraints(type, opts) do
    constraints =
      Keyword.take(opts, [
        :min,
        :max,
        :pattern,
        :const,
        :const_message,
        :message,
        :closed,
        :keys,
        :key_pattern
      ])

    case type do
      {kind, o} when is_list(o) ->
        {kind, Keyword.merge(o, constraints)}

      tuple ->
        put_elem(
          tuple,
          tuple_size(tuple) - 1,
          Keyword.merge(elem(tuple, tuple_size(tuple) - 1), constraints)
        )
    end
  end

  @doc "Resolves a vocabulary source to a list of strings."
  def resolve_vocabulary(values) when is_list(values), do: Enum.map(values, &stringify/1)

  def resolve_vocabulary({module, function, args}),
    do: module |> apply(function, args) |> resolve_vocabulary()

  def resolve_vocabulary({module, function, args, key}),
    do: module |> apply(function, args) |> Map.fetch!(key) |> resolve_vocabulary()

  @doc "Resolves a constant (`const:`) that may be a lazy source `{:source, mfa}` or `{:source, mfa, key}`."
  def resolve_const({:source, {m, f, a}}), do: m |> apply(f, a) |> stringify_list()

  def resolve_const({:source, {m, f, a, key}}), do: resolve_const({:source, {m, f, a}, key})

  def resolve_const({:source, {m, f, a}, key}),
    do: m |> apply(f, a) |> Map.fetch!(key) |> stringify_list()

  def resolve_const(value), do: value

  # Atoms become strings, also inside nested lists and maps (keys and values), so a producer's
  # `%{unit: :fraction, path: [...]}` entries compare equal to the JSON of a decoded artifact.
  defp stringify_list(value), do: stringify(value)

  defp stringify(value) when is_atom(value) and value not in [nil, true, false],
    do: Atom.to_string(value)

  defp stringify(values) when is_list(values), do: Enum.map(values, &stringify/1)

  defp stringify(%{__struct__: _} = value), do: value

  defp stringify(%{} = value), do: Map.new(value, fn {k, v} -> {stringify(k), stringify(v)} end)

  defp stringify(value), do: value
end
