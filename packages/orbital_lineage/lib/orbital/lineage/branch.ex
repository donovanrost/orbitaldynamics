defmodule Orbital.Lineage.Branch do
  @moduledoc """
  The branches stage: a derived planning branch built from one pressure event of a family's
  report row, and the disambiguation of branches that got the same id.

  A declaration:

      %{
        fragment: (term -> String.t()),          # makes a value usable in an id (default `fragment/1`)
        id: {prefix, [expression]},              # prefix <> the fragments joined with "_"
        label: {prefix, expression},
        metadata: [{key, expression}],           # nil values dropped; "derived_source" is added
        metadata_from: :row | :event,            # what the metadata expressions read (default :row)
        disambiguation: %{
          only_prefix: prefix | nil,             # only ids starting with this are renamed
          base_key: "x_branch_base_id",          # metadata keys recording the original id
          identity_key: "x_branch_identity",     #   and the suffix
          identity: {:first_stable, fields, stable?} | {:join, fields},
          duplicate_pass: boolean                # rename remaining duplicates with an index
        }
      }

  Expressions are `Orbital.Lineage.Rows` expressions over the report row.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Rows

  @doc """
  The branches (zero or one) for `event` of `row`, found at `source_path`. A list of events
  makes one branch with all of them (and none when it is empty); metadata expressions read
  the first event when `metadata_from: :event`.
  """
  @spec build(map(), map(), map() | [map()] | nil, String.t()) :: [map()]
  def build(_declaration, _row, nil, _source_path), do: []
  def build(_declaration, _row, [], _source_path), do: []

  def build(declaration, row, [event | _] = events, source_path),
    do: do_build(declaration, row, event, events, source_path)

  def build(declaration, row, event, source_path),
    do: do_build(declaration, row, event, [event], source_path)

  defp do_build(declaration, row, event, events, source_path) do
    env = %{}
    fragment = Map.get(declaration, :fragment, &fragment/1)
    metadata_row = if Map.get(declaration, :metadata_from) == :event, do: event, else: row
    {id_prefix, id_parts} = declaration.id
    {label_prefix, label_part} = declaration.label

    metadata =
      declaration.metadata
      |> Enum.map(fn {key, expression} -> {key, Rows.value(expression, metadata_row, env)} end)
      |> Map.new()
      |> Map.put("derived_source", source_path)
      |> Encoding.compact_map()

    [
      %{
        "id" => id_prefix <> Enum.map_join(id_parts, "_", &fragment.(Rows.value(&1, row, env))),
        "label" => label_prefix <> to_string(Rows.value(label_part, row, env)),
        "events" => events,
        "metadata" => metadata
      }
    ]
  end

  @doc """
  Makes a value usable in an id: its encoding with every run of characters outside
  `A-Za-z0-9._:@-` replaced by `_` and trimmed of `_`; `"unnamed"` when nothing is left.
  """
  @spec fragment(term()) :: String.t()
  def fragment(value) do
    value
    |> Encoding.encode_value()
    |> to_string()
    |> String.replace(~r/[^A-Za-z0-9._:@-]+/, "_")
    |> String.trim("_")
    |> case do
      "" -> "unnamed"
      fragment -> fragment
    end
  end

  @doc "Gives branches that share an id distinct ids (see the module documentation)."
  @spec disambiguate([map()], map()) :: [map()]
  def disambiguate(branches, %{disambiguation: rules} = declaration) do
    fragment = Map.get(declaration, :fragment, &fragment/1)

    id_counts = Enum.frequencies_by(branches, & &1["id"])

    branches
    |> Enum.with_index(1)
    |> Enum.map(fn {branch, index} ->
      id = branch["id"]

      if renamed?(rules, id) and Map.get(id_counts, id, 0) > 1 do
        suffix = branch |> identity(index, rules.identity) |> fragment.()

        branch
        |> Map.put("id", "#{id}_#{suffix}")
        |> Map.update("metadata", %{}, fn metadata ->
          metadata |> Map.put(rules.base_key, id) |> Map.put(rules.identity_key, suffix)
        end)
      else
        branch
      end
    end)
    |> then(&if(rules[:duplicate_pass], do: duplicate_pass(&1, rules), else: &1))
  end

  defp renamed?(%{only_prefix: prefix}, id) when is_binary(prefix),
    do: is_binary(id) and String.starts_with?(id, prefix)

  defp renamed?(_rules, _id), do: true

  defp events(branch), do: branch |> Map.get("events", []) |> List.wrap()

  defp identity(branch, _index, {:first_stable, fields, stable?}) do
    events = events(branch)
    event = List.first(events) || %{}

    fields
    |> Enum.map(&Map.get(event, &1))
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.find(stable?)
  end

  defp identity(branch, index, {:join, fields}) do
    branch
    |> events()
    |> Enum.flat_map(fn event -> Enum.map(fields, &Map.get(event, &1)) end)
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> case do
      [] -> index
      identifiers -> Enum.join(identifiers, "_")
    end
  end

  # Branches renamed above that still share an id get their position appended.
  defp duplicate_pass(branches, rules) do
    id_counts = Enum.frequencies_by(branches, & &1["id"])

    branches
    |> Enum.with_index(1)
    |> Enum.map(fn {branch, index} ->
      metadata = Map.get(branch, "metadata", %{})

      if Map.has_key?(metadata, rules.base_key) and Map.get(id_counts, branch["id"], 0) > 1 do
        suffix = "#{metadata[rules.identity_key]}_#{index}"

        branch
        |> Map.put("id", "#{metadata[rules.base_key]}_#{suffix}")
        |> Map.update("metadata", %{}, &Map.put(&1, rules.identity_key, suffix))
      else
        branch
      end
    end)
  end
end
