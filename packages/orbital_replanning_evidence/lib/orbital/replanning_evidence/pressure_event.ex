defmodule Orbital.ReplanningEvidence.PressureEvent do
  @moduledoc """
  One engine for the review-row pressure families (`*PressureEvents`): a family declares its event
  as a spec map and this module builds the event, its one-event branch and the branches of a
  source report from it.

  A spec has these keys (`value` below is a row field name, or a one-argument function of the
  row):

    * `:type` - the event `"type"`;
    * `:scope` - the event `"feedback_scope"`, also the last fallback of the feedback key;
    * `:reason` - the derivation reasons, a string (one reason) or a function of the row;
    * `:reviewable` - a function of the row: only reviewable rows press (anything else yields no
      event);
    * `:fields` - row fields copied unchanged into the event;
    * `:extra` - optional function of the row returning computed fields, merged after the rest;
    * `:key` - values tried in order for `"feedback_key"` (then `:scope`);
    * `:identity` - values tried in order, then the row index, for the branch identity;
    * `:prefixes` - `{id_prefix, label_prefix}` of the derived branch;
    * `:rows` - optional function of the source report returning `{row, source_path, index}` rows.

  Empty values are dropped from the event (`Encoding.compact_map/1`), and the event carries the
  row's operator-review trust boundary.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Branch
  alias Orbital.ReplanningEvidence.PressureSupport

  @type spec :: map()

  @doc "The pressure event of `row`, or `nil` when the row is not reviewable."
  @spec event(spec(), map(), String.t()) :: map() | nil
  def event(spec, row, source_path) do
    if spec.reviewable.(row), do: build(spec, row, source_path)
  end

  @doc "The derived one-event branch of `row` (`[]` when the row does not press)."
  @spec branch(spec(), map(), String.t(), term()) :: [map()]
  def branch(spec, row, source_path, index) do
    spec
    |> event(row, source_path)
    |> PressureSupport.event_branch(spec.prefixes, source_path, fn ->
      identity(spec, row, index)
    end)
  end

  @doc "The branches of the pressure rows the family's source-report reader finds in `sources`."
  @spec branches_from_sources(spec(), term()) :: [map()]
  def branches_from_sources(spec, sources) do
    PressureSupport.branches_from_sources(sources, spec.rows, &branch(spec, &1, &2, &3))
  end

  defp build(spec, row, source_path) do
    spec.fields
    |> Map.new(&{&1, row[&1]})
    |> Map.merge(%{
      "type" => spec.type,
      "derivation_reasons" => reasons(spec.reason, row),
      "feedback_source" => source_path,
      "feedback_scope" => spec.scope,
      "feedback_key" => Enum.find_value(spec.key, &value(row, &1)) || spec.scope,
      "trust_boundary" => PressureSupport.operator_review_trust_boundary(row)
    })
    |> Map.merge(Map.get(spec, :extra, fn _row -> %{} end).(row))
    |> Encoding.compact_map()
  end

  defp reasons(reason, _row) when is_binary(reason), do: [reason]
  defp reasons(reason, row), do: reason.(row)

  defp identity(spec, row, index) do
    (Enum.map(spec.identity, &value(row, &1)) ++ [index])
    |> Enum.find(&(&1 not in [nil, ""]))
    |> Branch.fragment()
  end

  defp value(row, field) when is_binary(field), do: row[field]
  defp value(row, fun) when is_function(fun, 1), do: fun.(row)
end
