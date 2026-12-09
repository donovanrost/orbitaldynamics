defmodule Orbital.Components.Catalog do
  @moduledoc "Revision-pinned component catalogs composed from caller-owned byte snapshots."
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Components.Catalog.Layer
  alias Orbital.Components

  @doc "Reference the layer supplied by the installed package."
  def builtin, do: :builtin

  @doc "Validate a caller-owned layer before resolving its cross-layer binding pins."
  defdelegate layer(files, declaration), to: Layer, as: :from_bytes
  def dataset, do: Layer.builtin!().dataset
  def load!, do: snapshot!()

  def snapshot! do
    {:ok, snapshot} = compose([builtin()])
    snapshot
  end

  def record(snapshot, id, revision), do: snapshot.records[{id, revision}]
  def binding(snapshot, id, revision), do: snapshot.bindings[{id, revision}]
  def records(snapshot), do: Map.values(snapshot.records)
  def bindings(snapshot), do: Map.values(snapshot.bindings)

  @doc "Compose validated layers in dependency order and verify their binding selections."
  def compose([_ | _] = layers) when length(layers) <= 1024 do
    initial = %{
      records: %{},
      bindings: %{},
      record_digests: %{},
      record_origins: %{},
      binding_origins: %{},
      layers: [],
      namespaces: MapSet.new(),
      ids: MapSet.new()
    }

    Enum.reduce_while(layers, {:ok, initial}, fn reference, {:ok, state} ->
      with {:ok, layer} <- materialize(reference),
           {:ok, next} <- append(state, layer) do
        {:cont, {:ok, next}}
      else
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, state} ->
        layers = Enum.reverse(state.layers)

        members =
          for {layer, i} <- Enum.with_index(layers), into: %{} do
            name = String.pad_leading(Integer.to_string(i), 4, "0") <> ".json"

            bytes =
              Encoding.canonical_json(%{
                "declaration" => layer.declaration,
                "sha256" => layer.dataset.sha256
              })

            {name, IO.iodata_to_binary(bytes)}
          end

        dataset =
          Dataset.collection!(
            %{"kind" => "component.catalog", "source" => "composed", "provenance" => %{}},
            members
          )

        {:ok,
         state
         |> Map.drop([:namespaces, :ids])
         |> Map.put(:layers, layers)
         |> Map.put(:dataset, dataset)}

      error ->
        error
    end
  end

  def compose(_),
    do: {:error, [Layer.issue(nil, nil, "$", "expected 1 to 1024 validated layers")]}

  defp materialize(:builtin), do: {:ok, Layer.builtin!()}

  defp materialize(%Layer{declaration: decl} = layer) do
    with {:ok, declaration} <- Layer.caller_declaration(decl) do
      namespaces = MapSet.new(declaration["namespaces"])

      owned? = fn
        {{id, _}, %{"id" => id}} when is_binary(id) ->
          MapSet.member?(namespaces, hd(:binary.split(id, ".")))

        _ ->
          false
      end

      if Enum.all?(layer.records, owned?) and Enum.all?(layer.bindings, owned?) do
        {:ok, layer}
      else
        {:error, [Layer.issue(declaration["id"], nil, "$.id", "namespace is not owned by layer")]}
      end
    end
  end

  defp materialize(_), do: {:error, [Layer.issue(nil, nil, "$", "expected a validated layer")]}

  defp append(state, layer) do
    id = layer.declaration["id"]
    namespaces = MapSet.new(layer.declaration["namespaces"])
    records = Map.merge(state.records, layer.records)
    digests = Map.merge(state.record_digests, layer.record_digests)

    cond do
      MapSet.member?(state.ids, id) ->
        {:error, [Layer.issue(id, nil, "$.id", "duplicate layer id")]}

      not MapSet.disjoint?(namespaces, state.namespaces) ->
        {:error, [Layer.issue(id, nil, "$.namespaces", "namespace already owned")]}

      true ->
        with [] <- resolve(layer, records, digests) do
          {:ok,
           %{
             state
             | records: records,
               record_digests: digests,
               bindings: Map.merge(state.bindings, layer.bindings),
               record_origins: Map.merge(state.record_origins, layer.record_origins),
               binding_origins: Map.merge(state.binding_origins, layer.binding_origins),
               layers: [Map.take(layer, [:declaration, :dataset]) | state.layers],
               namespaces: MapSet.union(namespaces, state.namespaces),
               ids: MapSet.put(state.ids, id)
           }}
        else
          issues -> {:error, issues}
        end
    end
  end

  defp resolve(layer, records, digests) do
    layer.bindings
    |> Stream.flat_map(fn {key, binding} ->
      pin = binding["component"]

      key_record = {pin["id"], pin["record_revision"]}

      case records[key_record] do
        nil ->
          [
            Layer.issue(
              layer.declaration["id"],
              layer.binding_paths[key],
              "$.component",
              "unknown component revision in this or lower layers"
            )
          ]

        record ->
          case Components.resolve_validated(binding, record, Map.fetch!(digests, key_record)) do
            {:ok, _} ->
              []

            {:error, issues} ->
              Enum.map(
                issues,
                &Map.merge(&1, %{
                  "layer" => layer.declaration["id"],
                  "file" => layer.binding_paths[key]
                })
              )
          end
      end
    end)
    |> Enum.take(100)
  end

  defdelegate decode!(bytes), to: Layer
end
