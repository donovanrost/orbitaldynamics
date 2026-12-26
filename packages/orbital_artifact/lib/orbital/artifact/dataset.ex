defmodule Orbital.Artifact.Dataset do
  @moduledoc """
  Exact-byte identity and descriptive provenance for an immutable reference dataset.

  Single-file digests cover the bytes the consumer read. A collection hashes a
  sorted GNU checksum manifest, with two spaces before each relative member name
  and a final newline on every row. Its byte count sums the member sizes.
  """

  alias Orbital.Artifact.Encoding

  @roles ~w(reference input generator lock licence documentation)
  @required ~w(kind sha256 byte_count source provenance)
  @optional ~w(version members)
  @enforce_keys [:kind, :sha256, :byte_count, :source, :provenance]
  defstruct @enforce_keys ++ [:version, :members]

  @doc "JSON Schema for the descriptor, including collection members."
  def schema do
    digest = %{"type" => "string", "pattern" => Orbital.Artifact.Patterns.sha256()}
    count = %{"type" => "integer", "minimum" => 0}

    text = %{
      "type" => "string",
      "minLength" => 1,
      "pattern" => Orbital.Artifact.Patterns.nonblank()
    }

    component =
      ~S"(?:[A-Za-z0-9_-][A-Za-z0-9._-]*|\.[A-Za-z0-9_-][A-Za-z0-9._-]*|\.\.[A-Za-z0-9._-]+)"

    member = %{
      "type" => "object",
      "required" => ~w(name sha256 byte_count),
      "additionalProperties" => false,
      "properties" => %{
        "name" => %{
          "type" => "string",
          "pattern" => "^#{component}(?:/#{component})*$"
        },
        "role" => %{"enum" => @roles},
        "sha256" => digest,
        "byte_count" => count
      }
    }

    %{
      "type" => "object",
      "required" => @required,
      "additionalProperties" => false,
      "properties" => %{
        "kind" => %{"type" => "string", "pattern" => Orbital.Artifact.Patterns.dataset_role()},
        "sha256" => digest,
        "byte_count" => count,
        "source" => text,
        "version" => text,
        "provenance" => %{"type" => "object"},
        "members" => %{
          "type" => "array",
          "minItems" => 1,
          "uniqueItems" => true,
          "items" => member
        }
      }
    }
  end

  @doc "Member shape for model-input locks whose members carry no role."
  def input_schema do
    update_in(schema(), ["properties", "members", "items", "properties"], &Map.delete(&1, "role"))
  end

  @doc "The portable content reference of a descriptor."
  def ref(%__MODULE__{kind: kind, sha256: digest}), do: kind <> "@sha256:" <> digest

  @doc "The JSON-shaped wire representation of a descriptor."
  def to_map(%__MODULE__{} = dataset) do
    dataset
    |> Map.from_struct()
    |> Map.reject(fn {_, v} -> is_nil(v) end)
    |> Map.new(fn {k, v} -> {Atom.to_string(k), v} end)
  end

  @doc "Construct a validated descriptor from JSON-shaped fields."
  def new!(fields) do
    case from_map(fields) do
      {:ok, dataset} -> dataset
      {:error, reason} -> raise ArgumentError, "invalid dataset: #{inspect(reason)}"
    end
  end

  @doc "Decode and validate a JSON-shaped descriptor."
  def from_map(
        %{
          "kind" => kind,
          "sha256" => sha,
          "byte_count" => count,
          "source" => source,
          "provenance" => provenance
        } = fields
      ) do
    with true <- Map.keys(fields) -- (@required ++ @optional) == [],
         true <- is_binary(kind) and Regex.match?(~r/\A[a-z0-9][a-z0-9._-]*\z/, kind),
         true <- digest?(sha) and count?(count) and text?(source),
         true <- not Map.has_key?(fields, "version") or text?(fields["version"]),
         true <- is_map(provenance) and Orbital.Artifact.JsonSafety.errors(provenance) == [],
         :ok <- verify_members(Map.fetch(fields, "members"), sha, count) do
      {:ok,
       %__MODULE__{
         kind: kind,
         sha256: sha,
         byte_count: count,
         source: source,
         provenance: provenance,
         version: fields["version"],
         members: fields["members"]
       }}
    else
      _ -> {:error, :invalid_dataset}
    end
  end

  def from_map(_), do: {:error, :invalid_dataset}

  @doc "Build a descriptor for named member byte strings."
  def collection!(fields, files) do
    members =
      files
      |> Enum.map(fn {name, bytes} ->
        %{
          "name" => name,
          "sha256" => Encoding.sha256_hex(bytes),
          "byte_count" => byte_size(bytes)
        }
      end)
      |> Enum.sort_by(& &1["name"])

    new!(
      Map.merge(fields, %{
        "members" => members,
        "sha256" => manifest_digest(members),
        "byte_count" => Enum.sum_by(members, & &1["byte_count"])
      })
    )
  end

  defp verify_members(:error, _, _), do: :ok

  defp verify_members({:ok, [_ | _] = members}, sha, count) do
    if Enum.all?(members, &member?/1) do
      names = Enum.map(members, & &1["name"])

      if names == Enum.sort(Enum.uniq(names)) and manifest_digest(members) == sha and
           Enum.sum_by(members, & &1["byte_count"]) == count, do: :ok, else: :error
    else
      :error
    end
  end

  defp verify_members(_, _, _), do: :error

  defp member?(%{"name" => name, "sha256" => sha, "byte_count" => count} = m) do
    (map_size(m) == 3 or (map_size(m) == 4 and m["role"] in @roles)) and text?(name) and
      Regex.match?(~r/\A[A-Za-z0-9._\/-]+\z/, name) and
      Enum.all?(String.split(name, "/"), &(&1 not in ["", ".", ".."])) and digest?(sha) and
      count?(count)
  end

  defp member?(_), do: false

  defp manifest_digest(members),
    do:
      members
      |> Enum.map(fn m -> [m["sha256"], "  ", m["name"], "\n"] end)
      |> Encoding.sha256_hex()

  defp digest?(v), do: is_binary(v) and Regex.match?(~r/\A[0-9a-f]{64}\z/, v)
  defp count?(v), do: is_integer(v) and v >= 0
  defp text?(v), do: is_binary(v) and String.valid?(v) and String.trim(v) != ""
end
