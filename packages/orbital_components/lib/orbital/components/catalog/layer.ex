defmodule Orbital.Components.Catalog.Layer do
  @moduledoc false
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Components.{Binding, Record}

  defstruct [
    :declaration,
    :dataset,
    records: %{},
    record_digests: %{},
    bindings: %{},
    record_origins: %{},
    binding_origins: %{},
    binding_paths: %{}
  ]

  @opaque t :: %__MODULE__{}

  @max_json 1_048_576
  @max_document 67_108_864
  @max_bytes 134_217_728
  @max_files 10_000
  def max_bytes, do: @max_bytes
  def max_files, do: @max_files
  def file_limit("documents/" <> _), do: @max_document
  def file_limit(_), do: @max_json

  def issue(layer, file, path, message),
    do: %{"layer" => layer, "file" => file, "path" => path, "message" => message}

  def builtin! do
    root = Application.app_dir(:orbital_components, "priv/catalog")

    files =
      Map.new(Path.wildcard(Path.join(root, "*/*")), fn path ->
        {Path.relative_to(path, root), File.read!(path)}
      end)

    {:ok, layer} =
      build(
        files,
        %{"id" => "builtin", "namespaces" => ["example"], "distribution" => "public"},
        :builtin
      )

    layer
  end

  def from_bytes(files, declaration), do: build(files, declaration, :caller)
  def caller_declaration(decl), do: declaration(decl, :caller)

  defp build(files, declaration, mode) do
    with {:ok, decl} <- declaration(declaration, mode),
         :ok <- check_files(files, decl["id"]),
         {:ok, docs} <- documents(files, decl["id"]),
         {:ok, layer} <- parse(files, docs, decl, mode) do
      fields =
        if mode == :builtin,
          do: %{
            "kind" => "component.catalog",
            "source" => "orbital_components/priv/catalog",
            "provenance" => %{"origin" => "synthetic_example"}
          },
          else: %{"kind" => "component.catalog", "source" => decl["id"], "provenance" => %{}}

      {:ok, %{layer | dataset: Dataset.collection!(fields, files)}}
    end
  end

  defp declaration(%{"id" => id, "namespaces" => ns} = d, mode) do
    distribution = Map.get(d, "distribution", "restricted")

    cond do
      Map.keys(d) -- ~w(id namespaces distribution) != [] ->
        error(nil, nil, "$", "unknown declaration field")

      not stem?(id) or (mode == :caller and id == "builtin") ->
        error(nil, nil, "$.id", "invalid or reserved layer id")

      not is_list(ns) or ns == [] or length(ns) > 1024 or not Enum.all?(ns, &stem?/1) or
          Enum.uniq(ns) != ns ->
        error(id, nil, "$.namespaces", "expected distinct namespace stems")

      mode == :caller and "example" in ns ->
        error(id, nil, "$.namespaces", "reserved namespace")

      distribution not in ~w(public restricted) ->
        error(id, nil, "$.distribution", "unknown distribution")

      true ->
        {:ok, %{"id" => id, "namespaces" => Enum.sort(ns), "distribution" => distribution}}
    end
  end

  defp declaration(_, _), do: error(nil, nil, "$", "expected layer id and namespaces")

  defp stem?(value),
    do:
      is_binary(value) and String.valid?(value) and
        Regex.match?(~r/\A[a-z][a-z0-9]*(?:_[a-z0-9]+)*\z/, value)

  defp error(id, file, path, message), do: {:error, [issue(id, file, path, message)]}

  defp check_files(files, id) when is_map(files) and map_size(files) in 1..@max_files do
    Enum.reduce_while(files, 0, fn {name, bytes}, total ->
      cond do
        not valid_path?(name) ->
          {:halt,
           error(
             id,
             if(is_binary(name) and String.valid?(name), do: name),
             "$",
             "invalid catalog member path"
           )}

        not is_binary(bytes) ->
          {:halt, error(id, name, "$", "expected file bytes")}

        byte_size(bytes) > file_limit(name) ->
          {:halt, error(id, name, "$", "file size limit exceeded")}

        total + byte_size(bytes) > @max_bytes ->
          {:halt, error(id, name, "$", "layer size limit exceeded")}

        true ->
          {:cont, total + byte_size(bytes)}
      end
    end)
    |> case do
      n when is_integer(n) -> :ok
      error -> error
    end
  end

  defp check_files(_, id), do: error(id, nil, "$", "expected 1 to 10000 files")

  def valid_path?(name) when is_binary(name) do
    Regex.match?(
      ~r/\A(?:(?:records|bindings)\/[a-zA-Z0-9_-][a-zA-Z0-9._-]*\.json|documents\/[a-z][a-z0-9]*(?:_[a-z0-9]+)*\.[a-zA-Z0-9]+)\z/,
      name
    )
  end

  def valid_path?(_), do: false

  defp documents(files, id) do
    Enum.reduce_while(files, {:ok, %{}}, fn
      {"documents/" <> name = path, bytes}, {:ok, docs} ->
        key = Path.rootname(name)

        if Map.has_key?(docs, key),
          do: {:halt, error(id, path, "$", "duplicate document id")},
          else: {:cont, {:ok, Map.put(docs, key, {path, Encoding.sha256_hex(bytes)})}}

      _, acc ->
        {:cont, acc}
    end)
  end

  defp parse(files, docs, decl, mode) do
    initial = {%__MODULE__{declaration: decl}, MapSet.new(), []}

    {layer, cited, issues} =
      Enum.reduce_while(Enum.sort_by(files, &elem(&1, 0)), initial, fn {path, bytes},
                                                                       {layer, cited, issues} ->
        case artifact(path, bytes, layer, docs, mode) do
          {:ok, next, ids} ->
            {:cont, {next, Enum.reduce(ids, cited, &MapSet.put(&2, &1)), issues}}

          {:error, errors} ->
            errors = issues ++ Enum.take(errors, 100 - length(issues))

            if length(errors) >= 100,
              do: {:halt, {layer, cited, errors}},
              else: {:cont, {layer, cited, errors}}
        end
      end)

    uncited =
      for {id, {path, _}} <- docs,
          not MapSet.member?(cited, id),
          do: issue(decl["id"], path, "$", "uncited document")

    case Enum.take(issues ++ uncited, 100) do
      [] -> {:ok, layer}
      errors -> {:error, errors}
    end
  end

  defp artifact("documents/" <> _, _, layer, _, _), do: {:ok, layer, []}

  defp artifact(path, bytes, layer, docs, mode) do
    id = layer.declaration["id"]

    {spec, revision, index} =
      if String.starts_with?(path, "records/"),
        do: {Record, "record_revision", :records},
        else: {Binding, "binding_revision", :bindings}

    with {:ok, item} <- decode(bytes),
         [] <- spec.issues(item) do
      key = {item["id"], item[revision]}

      cond do
        hd(String.split(item["id"], ".", parts: 2)) not in layer.declaration["namespaces"] ->
          error(id, path, "$.id", "namespace is not owned by layer")

        Map.has_key?(Map.fetch!(layer, index), key) ->
          error(id, path, "$." <> revision, "duplicate id and revision")

        true ->
          insert(index, key, item, layer, path, docs, mode)
      end
    else
      {:error, reason} -> error(id, path, "$", reason)
      issues -> {:error, Enum.map(issues, &Map.merge(&1, %{"file" => path, "layer" => id}))}
    end
  end

  defp decode(bytes) do
    {:ok, decode!(bytes)}
  rescue
    e in ArgumentError -> {:error, Exception.message(e)}
    _ in ErlangError -> {:error, "invalid JSON"}
  end

  defp insert(index, key, item, layer, path, docs, mode) do
    origin = Map.take(layer.declaration, ~w(id distribution))

    case index do
      :bindings ->
        {:ok,
         %{
           layer
           | bindings: Map.put(layer.bindings, key, item),
             binding_origins: Map.put(layer.binding_origins, key, origin),
             binding_paths: Map.put(layer.binding_paths, key, path)
         }, []}

      :records ->
        statuses =
          for {doc, entry} <- item["documents"], into: %{} do
            status =
              case {docs[doc], entry["sha256"]} do
                {{_, sha}, sha} -> "verified"
                {nil, nil} when mode == :caller -> "unpinned"
                {nil, _} when mode == :caller -> "not_supplied"
                _ -> :invalid
              end

            {doc, status}
          end

        errors =
          for {doc, :invalid} <- statuses,
              do:
                issue(
                  layer.declaration["id"],
                  path,
                  "$.documents.#{doc}.sha256",
                  "expected matching document bytes and digest"
                )

        if errors == [] do
          reviewed = Enum.all?(~w(reviewed_on reviewed_by), &Map.has_key?(item["curation"], &1))

          origin =
            Map.merge(origin, %{
              "documents" => statuses,
              "curation" => if(reviewed, do: "reviewed", else: "unreviewed")
            })

          {:ok,
           %{
             layer
             | records: Map.put(layer.records, key, item),
               record_digests: Map.put(layer.record_digests, key, Record.digest(item)),
               record_origins: Map.put(layer.record_origins, key, origin)
           }, Map.keys(statuses)}
        else
          {:error, errors}
        end
    end
  end

  @doc "Decode one complete JSON document, rejecting repeated keys at any depth."
  def decode!(bytes) do
    unless String.valid?(bytes), do: raise(ArgumentError, "invalid UTF-8")

    {value, _, rest} =
      :json.decode(bytes, :ok, %{
        object_start: fn _ -> %{} end,
        object_push: fn key, value, map ->
          if Map.has_key?(map, key), do: raise(ArgumentError, "duplicate JSON key")
          Map.put(map, key, value)
        end,
        object_finish: fn map, outer -> {map, outer} end
      })

    unless rest == "", do: raise(ArgumentError, "unexpected trailing JSON input")
    value
  end
end
