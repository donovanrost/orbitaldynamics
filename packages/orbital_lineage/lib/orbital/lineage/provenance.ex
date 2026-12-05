defmodule Orbital.Lineage.Provenance do
  @moduledoc """
  The provenance stage: what a later stage can say about the reports of a family from their
  summary alone.

  Two views of one family summary (see `Orbital.Lineage.Summary`):

    * `summary/4` - the *replay summary*: the summary's header, the fields copied or derived
      from it, and the pressure flags they imply;
    * `projection/2` - the summary's fields re-exposed under a prefix next to the other
      families' (`Orbital.Lineage.Project`).

  A replay summary declaration:

      %{
        model: "...",
        contract: "x_report.v1",               # default contract of a non-empty summary
        contract_mode: :any,                   # optional: keep any non-nil contract (default: non-blank strings)
        assumptions: %{...},                   # the replay_scope is added
        steps: [step],
        flags: Orbital.Lineage.Flags rules
      }

  Steps build the family fields from the source summary, in order, later steps able to read
  earlier fields: `{:copy, specs}` (see `Orbital.Lineage.Project.copy/2`),
  `{:fun, fun}` (`fun.(summary, fields) -> map`, merged in) and `{:merge, fun}`
  (`fun.(summary) -> map`).

  A projection declaration:

      %{
        prefix: "source_report_x_",
        identity: true,                        # optional: the contract, count, row_count and paths fields first
        fields: [{suffix, operation, source_field}],   # see Orbital.Lineage.Project
        flags: ["branch_local_...", {suffix, "replay_field"}]   # replay summary flags copied under the prefix
      }

  A projection with `:groups` instead of `:fields` runs each group's steps on a fresh map and
  prefixes its `:select`ed keys (default all): `{:project, specs}` adds projected fields,
  `{:acc, fun}` replaces the fields with `fun.(fields)` (a correlation), `{:fun, fun}` merges
  `fun.(family_summary, fields)`.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Project

  @doc "The replay summary of `summary` (see the module documentation)."
  @spec summary(map(), map(), String.t(), String.t()) :: map()
  def summary(declaration, summary, source, scope) do
    fields =
      Enum.reduce(declaration.steps, %{}, fn step, fields ->
        Map.merge(fields, step_fields(step, summary, fields))
      end)

    header = %{
      "model" => declaration.model,
      "source" => source,
      "contract" => contract(summary, declaration.contract, Map.get(declaration, :contract_mode)),
      "source_report_count" => Project.integer(summary, "count"),
      "source_report_row_count" => Project.integer(summary, "row_count"),
      "source_report_paths" => Map.get(summary, "paths") || [],
      "trust_boundary_status" => Map.get(summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(summary, "trust_boundaries", []),
      "assumptions" => Map.put(declaration.assumptions, "replay_scope", scope)
    }

    header
    |> Map.merge(fields)
    |> Project.with_flags(Map.get(declaration, :flags, []))
    |> Encoding.compact_map()
  end

  defp step_fields({:copy, specs}, summary, _fields), do: Project.copy(summary, specs)
  defp step_fields({:fun, fun}, summary, fields), do: fun.(summary, fields)
  defp step_fields({:merge, fun}, summary, _fields), do: fun.(summary)

  defp contract(summary, default, :any) when map_size(summary) > 0,
    do: Map.get(summary, "contract") || default

  defp contract(summary, default, _mode) when map_size(summary) > 0 do
    case Map.get(summary, "contract", default) do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp contract(_summary, _default, _mode), do: nil

  @doc "The prefixed fields of `declaration` projected from the family summaries of a refresh."
  @spec projection(map(), map(), String.t(), map()) :: map()
  def projection(declaration, summaries, family, replay_summary) do
    flags =
      Map.new(declaration.flags, fn
        {suffix, field} -> {declaration.prefix <> suffix, Map.get(replay_summary, field)}
        name -> {declaration.prefix <> name, Map.get(replay_summary, name)}
      end)

    declaration
    |> groups()
    |> Enum.reduce(flags, fn group, acc ->
      fields =
        Enum.reduce(group.steps, %{}, fn step, fields ->
          group_step(step, summaries, family, fields)
        end)

      keys = if group[:select], do: group.select, else: Map.keys(fields)
      Map.merge(acc, Map.new(keys, &{declaration.prefix <> &1, Map.get(fields, &1)}))
    end)
  end

  @identity [
    {"contract", :field},
    {"count", :identity_count},
    {"row_count", :identity_count},
    {"paths", :identity_field}
  ]

  defp groups(%{groups: groups}), do: groups

  defp groups(%{identity: true, fields: fields}),
    do: [%{steps: [{:project, @identity ++ fields}]}]

  defp groups(%{fields: fields}), do: [%{steps: [{:project, fields}]}]

  defp group_step({:project, specs}, summaries, family, fields),
    do: Map.merge(fields, Project.project(summaries, family, "", specs))

  defp group_step({:acc, fun}, _summaries, _family, fields), do: fun.(fields)

  defp group_step({:fun, fun}, summaries, family, fields),
    do: Map.merge(fields, fun.(summaries |> Map.get(family), fields))
end
