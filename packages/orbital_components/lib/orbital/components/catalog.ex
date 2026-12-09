defmodule Orbital.Components.Catalog do
  @moduledoc "Validated synthetic components, bindings and source document bytes shipped with the library."
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Components
  alias Orbital.Components.{Binding, Record}

  @doc """
  Read the bundled catalog and verify its contracts and binding pins. Bundled document ids
  name shared files under `documents/`. Each file must be cited with its exact SHA-256.
  """
  def load!, do: load(files())

  @doc "Verify one read of the bundled files and attach their exact-byte dataset descriptor."
  def snapshot! do
    files = files()
    Map.put(load(files), :dataset, descriptor(files))
  end

  defp load(files) do
    records = artifacts!(files, "records", Record)
    bindings = artifacts!(files, "bindings", Binding)
    documents = Map.filter(files, fn {path, _} -> String.starts_with?(path, "documents/") end)

    cited_paths =
      for {_, record} <- records, {id, document} <- record["documents"] do
        path = "documents/#{id}.md"
        bytes = Map.fetch!(documents, path)

        unless Encoding.sha256_hex(bytes) == document["sha256"],
          do: raise(ArgumentError, "document digest mismatch: #{id}")

        path
      end

    case Map.keys(documents) -- Enum.uniq(cited_paths) do
      [] -> :ok
      paths -> raise ArgumentError, "uncited catalog documents: #{Enum.join(paths, ", ")}"
    end

    for {id, binding} <- bindings do
      record = Map.fetch!(records, binding["component"]["id"])

      case Components.resolve(binding, record) do
        {:ok, _} -> :ok
        {:error, issues} -> raise ArgumentError, "invalid binding #{id}: #{inspect(issues)}"
      end
    end

    %{records: records, bindings: bindings, documents: documents}
  end

  @doc "Exact-byte collection descriptor for the bundled JSON and source documents."
  def dataset, do: descriptor(files())

  defp descriptor(files) do
    Dataset.collection!(
      %{
        "kind" => "component.catalog",
        "source" => "orbital_components/priv/catalog",
        "provenance" => %{"origin" => "synthetic_example"}
      },
      files
    )
  end

  defp files do
    root = Application.app_dir(:orbital_components, "priv/catalog")

    for path <- Path.wildcard(Path.join(root, "*/*")),
        into: %{},
        do: {Path.relative_to(path, root), File.read!(path)}
  end

  defp artifacts!(files, directory, spec) do
    for {path, bytes} <- files, Path.dirname(path) == directory, reduce: %{} do
      index ->
        artifact = decode!(bytes)

        case spec.issues(artifact) do
          [] -> :ok
          issues -> raise ArgumentError, "#{path}: #{inspect(issues)}"
        end

        id = artifact["id"]
        if Map.has_key?(index, id), do: raise(ArgumentError, "duplicate artifact id #{id}")
        Map.put(index, id, artifact)
    end
  end

  @doc "Decode one complete JSON document, rejecting repeated keys at any depth."
  def decode!(bytes) do
    {value, _, rest} =
      :json.decode(bytes, :ok, %{
        object_start: fn _ -> %{} end,
        object_push: fn key, value, map ->
          if Map.has_key?(map, key), do: raise(ArgumentError, "duplicate JSON key #{key}")
          Map.put(map, key, value)
        end,
        object_finish: fn map, outer -> {map, outer} end
      })

    unless rest == "", do: raise(ArgumentError, "unexpected trailing JSON input")
    value
  end
end
