defmodule Orbital.Components.Catalog do
  @moduledoc "Revision-pinned component catalogs composed from caller-owned byte snapshots."
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Components.Catalog.Layer
  alias Orbital.Components

  @doc "Read and validate the bundled layer."
  def builtin do
    root = Application.app_dir(:orbital_components, "priv/catalog")

    files =
      Map.new(Path.wildcard(Path.join(root, "*/*")), fn path ->
        {Path.relative_to(path, root), File.read!(path)}
      end)

    {:ok, layer} =
      Layer.build(
        files,
        %{"id" => "builtin", "namespaces" => ["example"], "distribution" => "public"},
        :builtin
      )

    layer
  end

  @doc "Validate a caller-owned layer before resolving its cross-layer binding pins."
  def layer(files, declaration), do: Layer.build(files, declaration, :caller)
  def dataset, do: builtin().dataset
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
      record_origins: %{},
      binding_origins: %{},
      layers: [],
      namespaces: MapSet.new(),
      ids: MapSet.new()
    }

    Enum.reduce_while(layers, {:ok, initial}, fn
      %Layer{} = layer, {:ok, state} ->
        case append(state, layer) do
          {:ok, next} -> {:cont, {:ok, next}}
          error -> {:halt, error}
        end

      _, _ ->
        {:halt, {:error, [Layer.issue(nil, nil, "$", "expected a validated layer")]}}
    end)
    |> case do
      {:ok, state} ->
        members =
          for {layer, i} <- Enum.with_index(layers), into: %{} do
            {Integer.to_string(i) <> ".json",
             IO.iodata_to_binary(
               Encoding.canonical_json(%{
                 "declaration" => layer.declaration,
                 "sha256" => layer.dataset.sha256
               })
             )}
          end

        dataset =
          Dataset.collection!(
            %{"kind" => "component.catalog", "source" => "composed", "provenance" => %{}},
            members
          )

        {:ok,
         state
         |> Map.drop([:namespaces, :ids])
         |> Map.put(:layers, Enum.reverse(state.layers))
         |> Map.put(:dataset, dataset)}

      error ->
        error
    end
  end

  def compose(_),
    do: {:error, [Layer.issue(nil, nil, "$", "expected 1 to 1024 validated layers")]}

  defp append(state, layer) do
    id = layer.declaration["id"]
    namespaces = MapSet.new(layer.declaration["namespaces"])
    records = Map.merge(state.records, layer.records)

    cond do
      MapSet.member?(state.ids, id) ->
        {:error, [Layer.issue(id, nil, "$.id", "duplicate layer id")]}

      not MapSet.disjoint?(namespaces, state.namespaces) ->
        {:error, [Layer.issue(id, nil, "$.namespaces", "namespace already owned")]}

      true ->
        with [] <- resolve(layer, records) do
          {:ok,
           %{
             state
             | records: records,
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

  defp resolve(layer, records) do
    layer.bindings
    |> Stream.flat_map(fn {key, binding} ->
      pin = binding["component"]

      case records[{pin["id"], pin["record_revision"]}] do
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
          case Components.resolve(binding, record) do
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
