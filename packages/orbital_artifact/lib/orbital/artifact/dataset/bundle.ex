defmodule Orbital.Artifact.Dataset.Bundle do
  @moduledoc """
  Verify a closed directory of regular files against an independently pinned
  dataset descriptor. Callers consume the returned member bytes. No caching.
  """
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Artifact.Dataset.{Provenance, Reader}

  @descriptor "dataset.json"
  @descriptor_limit 1_048_576
  @file_limit 32_000_000
  @total_limit 64_000_000

  def schema do
    Dataset.schema()
    |> Map.put("required", ~w(kind version source sha256 byte_count members provenance))
    |> put_in(["properties", "provenance"], Provenance.json_schema())
    |> put_in(["properties", "members", "items", "required"], ~w(name role sha256 byte_count))
  end

  def reference(%{descriptor: d}), do: reference(d)
  def reference(%Dataset{} = d), do: %{"ref" => Dataset.ref(d), "version" => d.version}

  def verify_ref(%{descriptor: d}, ref), do: verify_ref(d, ref)

  def verify_ref(%Dataset{} = d, %{"ref" => id, "version" => v} = r)
      when is_binary(id) and map_size(r) == 2 do
    cond do
      not String.starts_with?(id, d.kind <> "@sha256:") -> {:error, {:unknown_dataset, id}}
      v != d.version -> {:error, {:version_mismatch, d.kind, v, d.version}}
      id != Dataset.ref(d) -> {:error, {:digest_mismatch, d.kind, id, Dataset.ref(d)}}
      true -> :ok
    end
  end

  def verify_ref(_, _), do: {:error, :invalid_reference}

  def load!(root, pin) do
    case load(root, pin) do
      {:ok, b} -> b
      {:error, reason} -> raise ArgumentError, "invalid dataset #{root}: #{inspect(reason)}"
    end
  end

  def load(root, %{dataset: ref, sha256: sha}, opts \\ []) when is_binary(sha) do
    seam = opts[:read_seam]

    with {:ok, root} <- Reader.validate_root(root),
         {:ok, d} <- descriptor(root, sha, seam),
         :ok <- verify_ref(d, ref),
         :ok <- inventory(root, d.members),
         {:ok, members} <- read_members(root, d.members, seam) do
      {:ok, %{descriptor: d, members: members}}
    else
      {:error, reason} -> {:error, {ref["ref"], reason}}
    end
  end

  defp descriptor(root, sha, seam) do
    with {:ok, stat} <- descriptor_stat(root),
         {:ok, bytes} <- Reader.read(root, @descriptor, sha, stat.size, @descriptor_limit, seam),
         {:ok, fields} <- decode_json_strict(bytes),
         do: validate(fields)
  end

  @doc "Compare regenerated files with the local descriptor without changing any pins."
  def check(root) do
    with {:ok, root} <- Reader.validate_root(root),
         {:ok, d} <- descriptor(root, nil, nil) do
      errors = inventory_errors(root, d.members)
      drift = for m <- d.members, {:error, reason} <- [read_member(root, m, nil)], do: reason

      case errors ++ drift do
        [] -> :ok
        problems -> {:error, problems}
      end
    end
  end

  defp descriptor_stat(root) do
    case File.lstat(Path.join(root, @descriptor)) do
      {:ok, stat} -> {:ok, stat}
      {:error, reason} -> {:error, {:file_error, @descriptor, reason}}
    end
  end

  defp validate(fields) do
    with {:ok, d} <- Dataset.from_map(fields),
         true <- d.version != nil and is_list(d.members),
         [] <- Provenance.issues(d.provenance) do
      roles = Map.new(d.members, &{&1["name"], &1["role"]})
      generator = d.provenance["generator"]
      licence = d.provenance["licence"]

      cond do
        d.byte_count > @total_limit ->
          {:error, :total_size_exceeds_limit}

        Enum.any?(roles, fn {name, _} -> String.downcase(hd(Path.split(name))) == @descriptor end) ->
          {:error, :reserved_member}

        Enum.any?(roles, fn {_, r} -> is_nil(r) end) ->
          {:error, :missing_role}

        Enum.uniq_by(d.members, &String.downcase(&1["name"])) != d.members ->
          {:error, :duplicate_member}

        Enum.uniq_by(generator["inputs"], & &1["name"]) != generator["inputs"] ->
          {:error, :duplicate_input}

        not matches_role?(roles, generator["entries"], "generator") ->
          {:error, :invalid_generator_entries}

        not matches_role?(roles, licence["texts"], "licence") ->
          {:error, :invalid_licence_texts}

        true ->
          {:ok, d}
      end
    else
      other -> {:error, {:invalid_descriptor, other}}
    end
  end

  defp matches_role?(roles, names, role) do
    Enum.sort(names) == Enum.sort(for {name, ^role} <- roles, do: name)
  end

  # Only descend into directories declared by the inventory.
  defp inventory(root, members) do
    case inventory_errors(root, members) do
      [] -> :ok
      [first | _] -> {:error, first}
    end
  end

  defp inventory_errors(root, members) do
    tree = Enum.reduce(members, %{}, fn m, acc -> add(acc, Path.split(m["name"])) end)
    compare_tree(root, "", Map.put(tree, @descriptor, :file))
  catch
    :conflict -> [:member_path_conflict]
  end

  defp add(:file, _), do: throw(:conflict)

  defp add(tree, [name]),
    do: if(Map.has_key?(tree, name), do: throw(:conflict), else: Map.put(tree, name, :file))

  defp add(tree, [dir | rest]), do: Map.put(tree, dir, add(Map.get(tree, dir, %{}), rest))

  defp compare_tree(root, dir, tree) do
    case File.ls(Path.join(root, dir)) do
      {:ok, files} ->
        names = Map.keys(tree)
        missing = for name <- names -- files, do: {:missing_member, Path.join(dir, name)}
        extra = for name <- files -- names, do: {:extra_member, Path.join(dir, name)}

        children =
          Enum.flat_map(tree, fn
            {_, :file} ->
              []

            {name, sub} ->
              relative = Path.join(dir, name)

              case File.lstat(Path.join(root, relative)) do
                {:ok, %{type: :directory}} -> compare_tree(root, relative, sub)
                _ -> [{:invalid_directory, relative}]
              end
          end)

        missing ++ extra ++ children

      {:error, reason} ->
        [{:file_error, dir, reason}]
    end
  end

  defp read_member(root, m, seam) do
    Reader.read(root, m["name"], m["sha256"], m["byte_count"], @file_limit, seam)
  end

  defp read_members(root, members, seam) do
    Enum.reduce_while(members, {:ok, %{}}, fn m, {:ok, acc} ->
      name = m["name"]

      case read_member(root, m, seam) do
        {:ok, bytes} -> {:cont, {:ok, Map.put(acc, name, bytes)}}
        error -> {:halt, error}
      end
    end)
  end

  @doc "Refresh sizes and digests of an explicitly reviewed member list."
  def seal!(root) do
    {:ok, root} = Reader.validate_root(root)
    path = Path.join(root, @descriptor)

    {:ok, raw} =
      Reader.read(root, @descriptor, nil, File.lstat!(path).size, @descriptor_limit, nil)

    {:ok, fields} = decode_json_strict(raw)
    roles = Map.new(fields["members"], &{&1["name"], &1["role"]})
    :ok = inventory(root, fields["members"])

    {files, _} =
      Enum.map_reduce(roles, @total_limit, fn {name, _}, remaining ->
        size = File.lstat!(Path.join(root, name)).size
        {:ok, bytes} = Reader.read(root, name, nil, size, min(@file_limit, remaining), nil)
        {{name, bytes}, remaining - size}
      end)

    d = Dataset.collection!(fields, files)
    members = Enum.map(d.members, &Map.put(&1, "role", roles[&1["name"]]))
    {:ok, sealed} = validate(Dataset.to_map(%{d | members: members}))
    bytes = IO.iodata_to_binary(Encoding.canonical_json(Dataset.to_map(sealed))) <> "\n"

    if byte_size(bytes) > @descriptor_limit,
      do: raise(ArgumentError, "descriptor exceeds size limit")

    Orbital.Artifact.SafeOutput.write!(path, bytes)
    %{dataset: reference(sealed), sha256: Encoding.sha256_hex(bytes)}
  end

  @doc "Return the digest of an external input required by a generator."
  def input_digest!(%{descriptor: d}, name) do
    case Enum.find(d.provenance["generator"]["inputs"], &(&1["name"] == name)) do
      nil -> raise ArgumentError, "missing input #{name} for #{d.kind}"
      input -> input["sha256"]
    end
  end

  def decode_json_strict(bytes) when is_binary(bytes) do
    object_push = fn key, value, entries ->
      if Enum.any?(entries, fn {existing_key, _value} -> existing_key == key end) do
        throw({:duplicate_json_key, key})
      else
        [{key, value} | entries]
      end
    end

    try do
      case :json.decode(bytes, :ok, %{object_push: object_push}) do
        {value, :ok, rest} ->
          if String.trim(rest) == "" do
            {:ok, value}
          else
            {:error, {:invalid_json, :trailing_bytes}}
          end
      end
    rescue
      error -> {:error, {:invalid_json, Exception.message(error)}}
    catch
      {:duplicate_json_key, key} -> {:error, {:duplicate_json_key, key}}
      kind, reason -> {:error, {:invalid_json, {kind, reason}}}
    end
  end

  def decode_json_strict(_bytes), do: {:error, {:invalid_json, :not_binary}}
end
