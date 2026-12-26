defmodule Orbital.Artifact.Spec.Publication do
  @moduledoc """
  Builds a standalone schema with local references. Contract fields validate a
  root instance, while named fragments use the embedded required-field list.
  """

  alias Orbital.Artifact.{Encoding, Spec.JsonSchema}

  def document(spec, contracts, header) do
    root = JsonSchema.publication_body(spec, :root)
    defs = definitions(root, contracts, %{})
    compact(Map.merge(header, root), defs)
  end

  # Mark a definition before following its children so cycles terminate.
  defp definitions(%{"$ref" => "#/$defs/" <> name}, contracts, defs) do
    if Map.has_key?(defs, name) do
      defs
    else
      body =
        case Map.fetch(contracts, name) do
          {:ok, %{"spec_module" => module}} ->
            JsonSchema.publication_body(module.__spec__(), :root)

          :error ->
            module = Module.safe_concat([name])
            JsonSchema.publication_body(module.__spec__(), :embedded)
        end

      definitions(body, contracts, Map.put(defs, name, body))
    end
  end

  defp definitions(map, contracts, defs) when is_map(map),
    do: Enum.reduce(map, defs, fn {_, child}, acc -> definitions(child, contracts, acc) end)

  defp definitions(list, contracts, defs) when is_list(list),
    do: Enum.reduce(list, defs, &definitions(&1, contracts, &2))

  defp definitions(_, _, defs), do: defs

  # Frozen row schemas also contain large repeated anonymous objects. Only walk
  # schema-valued keywords: a map inside const or enum is literal instance data.
  def compact(root, defs \\ %{}) do
    {doc, counts} = walk(Map.put(root, "$defs", defs), %{}, &count/3)

    {doc, shared} =
      walk(doc, %{}, fn original, schema, acc ->
        {schema, acc} = split_wide_object(schema, acc)

        if Map.get(counts, original, 0) > 1 do
          key = "shared_" <> Encoding.content_digest(schema)
          {%{"$ref" => "#/$defs/" <> key}, Map.put(acc, key, schema)}
        else
          {schema, acc}
        end
      end)

    case Map.merge(doc["$defs"], shared) do
      empty when map_size(empty) == 0 -> Map.delete(doc, "$defs")
      all -> Map.put(doc, "$defs", all)
    end
  end

  # Some validators generate a single function for every property of an
  # object. Split very wide open rows to bound the generated stack frame.
  defp split_wide_object(%{"properties" => props, "additionalProperties" => true} = schema, defs)
       when map_size(props) > 500 do
    {refs, defs} =
      props
      |> Enum.sort()
      |> Enum.chunk_every(100)
      |> Enum.map_reduce(defs, fn fields, acc ->
        group = %{"properties" => Map.new(fields)}
        key = "fields_" <> Encoding.content_digest(group)
        {%{"$ref" => "#/$defs/" <> key}, Map.put(acc, key, group)}
      end)

    {schema |> Map.delete("properties") |> Map.update("allOf", refs, &(&1 ++ refs)), defs}
  end

  defp split_wide_object(schema, defs), do: {schema, defs}

  defp count(_, %{"properties" => props} = schema, counts) when map_size(props) >= 3,
    do: {schema, Map.update(counts, schema, 1, &(&1 + 1))}

  defp count(_, schema, counts), do: {schema, counts}

  defp walk(map, acc, fun) when is_map(map) do
    {entries, acc} =
      Enum.map_reduce(map, acc, fn {key, value}, state ->
        {value, state} =
          cond do
            key in ["properties", "$defs", "patternProperties", "dependentSchemas"] ->
              {pairs, state} =
                Enum.map_reduce(value, state, fn {name, sub}, s ->
                  {schema, s} = walk(sub, s, fun)
                  {{name, schema}, s}
                end)

              {Map.new(pairs), state}

            key in ["anyOf", "oneOf", "allOf", "prefixItems"] ->
              Enum.map_reduce(value, state, &walk(&1, &2, fun))

            key in [
              "if",
              "then",
              "else",
              "not",
              "items",
              "contains",
              "additionalProperties",
              "propertyNames"
            ] ->
              walk(value, state, fun)

            true ->
              {value, state}
          end

        {{key, value}, state}
      end)

    fun.(map, Map.new(entries), acc)
  end

  defp walk(value, acc, _), do: {value, acc}
end
