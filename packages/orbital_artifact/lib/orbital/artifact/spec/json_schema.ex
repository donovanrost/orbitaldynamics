defmodule Orbital.Artifact.Spec.JsonSchema do
  @moduledoc """
  JSON Schema derived from an `Orbital.Artifact.Spec`.

  Two forms:

    * `inline/1`: the schema of the object the spec describes. Used as the property
      schema of a `nested/1` field and as the `$defs` entry of a nested contract.
    * `document/2`: the exported document: `$schema`, `$id`, `title`, the inline
      schema, `x-orbital-dynamics` metadata and `$defs` for each directly nested
      contract. Publication uses local references instead of inline copies.

  Derivation rules (type -> schema):

      :string                  {"type":"string"}
      :stable_id               {"type":"string","pattern":<stable id pattern>}
      :integer / :number       {"type":"integer"|"number"} + minimum/maximum
      :boolean                 {"type":"boolean"}
      :map / :list             {"type":"object"} / {"type":"array"}
      :json_term               {}
      enum(vocab)              {"type":"string","enum":[...]}
      vector(n)                number array with minItems = maxItems = n
      list_of(t)               {"type":"array","items":schema(t)} + minItems/maxItems
      map_of(t, keys: vocab)   {"type":"object","additionalProperties":schema(t),
                               "propertyNames":{"enum":[...]}}
      one_of(ts)               {"oneOf":[...]}
      object / nested(M)       {"type":"object","additionalProperties":true,
                               "required":[...],"properties":{...}}
      contract(name)           {"type":"object"} (the contract itself is a `$defs` entry)

  `const:` adds `"const"`, a field `description:` adds `"description"`, and a field
  `schema:` option is merged last for keywords that cannot be derived.
  """

  alias Orbital.Artifact.Spec
  alias Orbital.Artifact.StableIdValidation
  alias Orbital.Artifact.Spec.Types

  @doc """
  The inline schema of `spec`. `mode` is `:root` (the contract itself) or `:embedded`
  (as the item/property schema of a parent): `required: :standalone` fields are only
  listed under `required` in `:root` mode.
  """
  @spec inline(Spec.t(), :root | :embedded) :: map()
  def inline(%Spec{} = spec, mode \\ :root),
    do: object_schema(spec.fields, spec.closed, spec.schema_keywords, mode, :inline)

  @doc """
  The exported document for `spec`.

  Options (all required unless noted):
    * `:json_schema_draft`, `:id_base`, `:title_prefix`: wrapper constants;
    * `:compatibility_policy`, `:identity_policy`: embedded under `x-orbital-dynamics`;
    * `:def_fun` (optional): `(name -> {:ok, schema} | :error)` for nested contracts that
      are not spec-backed yet (the legacy builder).
  """
  @spec document(Spec.t(), keyword()) :: map()
  def document(%Spec{} = spec, opts) do
    defs = nested_definitions(spec, opts)

    spec
    |> wrapped(opts, true)
    |> then(&if(defs == %{}, do: &1, else: Map.put(&1, "$defs", defs)))
  end

  defp wrapped(%Spec{} = spec, opts, include_policies?) do
    metadata = %{
      "schema_contract" => spec.contract,
      "artifact_family" => spec.family,
      "schema_version" => spec.version,
      "nested_contracts" => Spec.nested_contracts(spec),
      "validation_mode" => "top_level_compatibility_export",
      "nested_contract_definition_scope" => "direct_declared_contracts",
      "executable_contract" => true
    }

    metadata =
      if include_policies? do
        compatibility = Keyword.fetch!(opts, :compatibility_policy)
        identity = Keyword.fetch!(opts, :identity_policy)

        Map.merge(metadata, %{
          "compatibility_policy" => compatibility,
          "identity_policy" => identity,
          "compatibility_policy_version" => compatibility["policy_version"],
          "identity_policy_version" => identity["policy_version"]
        })
      else
        Map.merge(metadata, %{
          "compatibility_policy_version" =>
            Keyword.fetch!(opts, :compatibility_policy)["policy_version"],
          "identity_policy_version" => Keyword.fetch!(opts, :identity_policy)["policy_version"]
        })
      end

    spec
    |> inline(:root)
    |> Map.merge(%{
      "$schema" => Keyword.fetch!(opts, :json_schema_draft),
      "$id" => "#{Keyword.fetch!(opts, :id_base)}#{spec.contract}.schema.json",
      "title" => "#{Keyword.fetch!(opts, :title_prefix)}#{spec.contract}",
      "x-orbital-dynamics" => metadata
    })
  end

  @doc """
  The `$defs` entry for `spec` when a parent nests it: the document without policies.
  """
  @spec definition(Spec.t(), keyword()) :: map()
  def definition(%Spec{} = spec, opts), do: wrapped(spec, opts, false)

  defp nested_definitions(spec, opts) do
    spec
    |> Spec.nested_contracts()
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.flat_map(fn name ->
      case definition(spec, name, opts) do
        {:ok, schema} -> [{name, schema}]
        :error -> []
      end
    end)
    |> Map.new()
  end

  defp definition(spec, name, opts) do
    with {:ok, _module, %{"spec_module" => module}} <-
           (spec.catalog || Orbital.Artifact.Catalog).fetch(name) do
      {:ok, definition(module.__spec__(), opts)}
    else
      _ ->
        case Keyword.get(opts, :def_fun) do
          nil -> :error
          fun -> fun.(name)
        end
    end
  end

  # --- schema pieces ---------------------------------------------------------

  defp object_schema(fields, closed?, keywords, mode, style) do
    required =
      for %{required: required, name: name} <- fields,
          required == true or (required == :standalone and mode == :root),
          do: name

    %{
      "type" => "object",
      "additionalProperties" => not closed?,
      "properties" => Map.new(fields, &{&1.name, field_schema(&1, style)})
    }
    |> put_unless_empty("required", required)
    |> Map.merge(resolve_keywords(keywords))
  end

  defp resolve_keywords({module, function, args}),
    do: module |> apply(function, args) |> Map.new(fn {k, v} -> {to_string(k), v} end)

  defp resolve_keywords(keywords), do: keywords

  defp field_schema(field, style) do
    field.type
    |> type_schema(style)
    |> check_reference!(field.schema)
    |> nullable_schema(field.null_in_schema)
    |> put_present("description", field.description)
    |> Map.merge(field.schema)
  end

  # Draft 2020-12 intersects sibling constraints with the reference target.
  # A structural override would have replaced those keys in the inline form.
  defp check_reference!(%{"$ref" => ref} = schema, overrides) do
    annotations = ~w(description title $comment deprecated examples)
    siblings = (Map.keys(Map.delete(schema, "$ref")) ++ Map.keys(overrides)) -- annotations

    if siblings != [],
      do: raise(ArgumentError, "structural override on #{ref}: #{inspect(siblings)}")

    schema
  end

  defp check_reference!(schema, _), do: schema

  # An explicit `nullable: true` is exported as `"type": [t, "null"]`.
  defp nullable_schema(%{"$ref" => _} = schema, true),
    do: %{"anyOf" => [schema, %{"type" => "null"}]}

  defp nullable_schema(%{"type" => type} = schema, true) when is_binary(type),
    do: schema |> Map.put("type", [type, "null"]) |> nullable_enum()

  defp nullable_schema(schema, _nullable), do: schema

  defp nullable_enum(%{"enum" => values} = schema), do: Map.put(schema, "enum", values ++ [:null])
  defp nullable_enum(schema), do: schema

  @doc "The schema of a single type."
  def type_schema(type), do: type_schema(type, :inline)

  @doc false
  def publication_body(spec, mode),
    do: object_schema(spec.fields, spec.closed, spec.schema_keywords, mode, :publish)

  defp type_schema({:string, opts}, _style),
    do: %{"type" => "string"} |> constraints(opts, :string)

  defp type_schema({:stable_id, opts}, _style),
    do:
      %{"type" => "string", "pattern" => StableIdValidation.pattern()}
      |> constraints(opts, :string)

  defp type_schema({:integer, opts}, _style),
    do: %{"type" => "integer"} |> constraints(opts, :number)

  defp type_schema({:number, opts}, _style),
    do: %{"type" => "number"} |> constraints(opts, :number)

  defp type_schema({:boolean, opts}, _style),
    do: %{"type" => "boolean"} |> constraints(opts, :none)

  defp type_schema({:map, opts}, _style), do: %{"type" => "object"} |> constraints(opts, :none)
  defp type_schema({:list, opts}, _style), do: %{"type" => "array"} |> constraints(opts, :none)
  defp type_schema({:json_term, opts}, _style), do: constraints(%{}, opts, :none)
  defp type_schema({:null, opts}, _style), do: %{"type" => "null"} |> constraints(opts, :none)

  defp type_schema({:enum, source, opts}, _style),
    do:
      %{"type" => "string", "enum" => Types.resolve_vocabulary(source)}
      |> constraints(opts, :none)

  defp type_schema({:vector, n, opts}, _style),
    do:
      %{"type" => "array", "items" => %{"type" => "number"}, "minItems" => n, "maxItems" => n}
      |> constraints(opts, :none)

  defp type_schema({:list_of, item, opts}, style),
    do: %{"type" => "array", "items" => type_schema(item, style)} |> constraints(opts, :items)

  defp type_schema({:map_of, item, opts}, style) do
    %{"type" => "object", "additionalProperties" => type_schema(item, style)}
    |> put_present(
      "propertyNames",
      cond do
        opts[:keys] -> %{"enum" => Types.resolve_vocabulary(opts[:keys])}
        opts[:key_pattern] -> %{"pattern" => opts[:key_pattern]}
        true -> nil
      end
    )
    |> constraints(opts, :none)
  end

  defp type_schema({:object, fields, opts}, style),
    do:
      object_schema(fields, Keyword.get(opts, :closed, false), %{}, :embedded, style)
      |> constraints(opts, :none)

  defp type_schema({:nested, module, opts}, :publish),
    do: %{"$ref" => "#/$defs/#{inspect(module)}"} |> constraints(opts, :none)

  defp type_schema({:contract, name, opts}, :publish),
    do: %{"$ref" => "#/$defs/#{name}"} |> constraints(opts, :none)

  defp type_schema({:nested, module, opts}, _style),
    do: inline(module.__spec__(), :embedded) |> constraints(opts, :none)

  defp type_schema({:contract, _name, opts}, _style),
    do: %{"type" => "object"} |> constraints(opts, :none)

  defp type_schema({:one_of, types, opts}, style),
    do: %{"oneOf" => Enum.map(types, &type_schema(&1, style))} |> constraints(opts, :none)

  defp constraints(schema, opts, kind) do
    schema
    |> put_present(
      "const",
      if(Keyword.has_key?(opts, :const), do: {:ok, Types.resolve_const(opts[:const])})
    )
    |> put_present("pattern", if(kind == :string, do: opts[:pattern]))
    |> put_present(range_key(kind, :min), opts[:min])
    |> put_present(range_key(kind, :max), opts[:max])
  end

  defp range_key(:number, :min), do: "minimum"
  defp range_key(:number, :max), do: "maximum"
  defp range_key(:string, :min), do: "minLength"
  defp range_key(:string, :max), do: "maxLength"
  defp range_key(:items, :min), do: "minItems"
  defp range_key(:items, :max), do: "maxItems"
  defp range_key(:none, _), do: nil

  defp put_present(map, _key, nil), do: map
  defp put_present(map, nil, _value), do: map
  defp put_present(map, key, {:ok, value}), do: Map.put(map, key, value)
  defp put_present(map, key, value), do: Map.put(map, key, value)

  defp put_unless_empty(map, _key, []), do: map
  defp put_unless_empty(map, key, value), do: Map.put(map, key, value)
end
