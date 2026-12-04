defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ContactNetworkCollection do
  @moduledoc false

  # Collects the reports of one contact network family (contact filter,
  # allocation, contention and contention resolution, contact intent,
  # constraint, link capacity, station calendar and station reservation)
  # from a candidate refresh. A family declares where its reports live:
  #
  #   * `:direct` - fields read under `accepted_planning_state`, then
  #     `mission_state`, then the refresh root;
  #   * `:result_artifact` - what each source result artifact contributes:
  #     `:artifact` (the artifact itself), a field, or a nested field path;
  #   * `:review` - how an operator review package or cadence import manifest
  #     rebuilds the family's reports from its rows (`nil` when it cannot);
  #   * `:entries`, `:build_entries` and `:report?` - the family's recognizers.
  #
  # Reports are collected in that order (direct, result artifact, operator
  # review, cadence import), filtered with `:report?` and key-stringified.
  # Family values are encoded preserving keyword lists as lists; artifacts and
  # collected reports turn keyword lists into maps.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.CollectionReviewArtifactTraversal
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EmbeddedRowFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @scopes ["accepted_planning_state", "mission_state"]

  @review_artifacts [
    {"source_operator_review_package", "operator_review_package"},
    {"source_cadence_import_manifest", "cadence_import_manifest"}
  ]

  def reports(refresh, source_result_artifacts_fun, inherit_fun, family) do
    entries = Keyword.fetch!(family, :entries)
    report? = Keyword.fetch!(family, :report?)

    refresh
    |> direct_reports(Keyword.fetch!(family, :direct), entries)
    |> Kernel.++(
      result_artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_fun,
        Keyword.fetch!(family, :result_artifact),
        entries
      )
    )
    |> Kernel.++(
      review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_fun,
        Keyword.get(family, :review),
        Keyword.get(family, :build_entries, &build_entries/3)
      )
    )
    |> Enum.filter(fn {_path, report} -> report?.(report) end)
    |> Enum.map(fn {path, report} -> {path, ValueEncoding.stringify_keys(report)} end)
  end

  @doc "Entries of a value (a map or a list of them) a builder turns into reports."
  def build_entries(path, value, builder) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      builder.(entry_path, stringify_keys(entry_value))
    end)
  end

  @doc """
  The report a review package or import manifest (`artifact_key`) carries in its
  `review_type` rows, `review` being `{review_type, import_action, rows_key}`;
  `nil` when it has none.
  """
  def review_report(artifact_key, path, %{} = container, review, row_fun, report_fun) do
    {review_type, import_action, rows_key} = review

    EmbeddedRowFallbacks.from_rows(
      "#{path}.rows.#{rows_key}",
      "#{artifact_key}.rows.#{rows_key}",
      review_rows(artifact_key, container, review_type, import_action, row_fun),
      container,
      report_fun
    )
  end

  def review_rows(artifact_key, %{} = container, review_type, import_action, row_fun) do
    container
    |> Map.get("rows", [])
    |> Enum.map(&stringify_keys/1)
    |> Enum.filter(&review_row?(artifact_key, &1, review_type, import_action))
    |> Enum.map(row_fun)
    |> Enum.reject(&is_nil/1)
  end

  @doc """
  A review or import row with the family row it embeds (the first of
  `embedded_keys` found on the row or its `source_review_row`) merged in and
  `defaults` filled.
  """
  def review_row(%{} = row, embedded_keys, defaults) do
    embedded = row |> embedded_row(embedded_keys) |> stringify_keys()

    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded)
    |> then(&Enum.reduce(defaults, &1, fn {key, value}, acc -> Map.put_new(acc, key, value) end))
    |> compact_map()
  end

  @doc "A preserved-rows report: `fields` plus the artifact's provenance and trust boundary."
  def report(fields, artifact) do
    fields
    |> maybe_put("provenance", Map.get(artifact, "provenance"))
    |> maybe_put("trust_boundary", trust_boundary(artifact))
    |> compact_map()
  end

  def trust_boundary(artifact) do
    artifact = stringify_keys(artifact)

    Map.get(artifact, "trust_boundary") ||
      get_in(artifact, ["provenance", "trust_boundary"]) ||
      get_in(artifact, ["metadata", "trust_boundary"]) ||
      get_in(artifact, ["assumptions", "trust_boundary"])
  end

  @doc "Counts of the rows' normalized `field` values; `nil` when there are none."
  def count_rows(rows, field, normalize \\ &normalized_token/1) do
    rows
    |> Enum.map(&normalize.(Map.get(&1, field)))
    |> frequencies()
  end

  def frequencies(values) do
    values
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  def normalized_token(value) do
    case encode_value(value) do
      nil ->
        nil

      value ->
        value
        |> String.trim()
        |> String.downcase()
        |> String.replace(~r/[\s-]+/, "_")
        |> String.trim("_")
    end
  end

  def stringify_keys(value), do: ValueEncoding.stringify_keys_preserving_lists(value)
  def encode_value(value), do: ValueEncoding.encode_value_preserving_lists(value)

  defp direct_reports(refresh, fields, entries) do
    scoped_sources =
      Enum.flat_map(@scopes, fn scope ->
        Enum.map(fields, &{"#{scope}.#{&1}", get_in(refresh, [scope, &1])})
      end)

    (scoped_sources ++ Enum.map(fields, &{&1, Map.get(refresh, &1)}))
    |> Enum.flat_map(fn {path, value} -> entries.(path, value) end)
  end

  defp result_artifact_reports(refresh, source_result_artifacts_fun, inherit_fun, fields, entries) do
    refresh
    |> source_result_artifacts_fun.()
    |> Enum.flat_map(fn {path, artifact} ->
      artifact = ValueEncoding.stringify_keys(artifact)

      fields
      |> Enum.map(&artifact_source(path, artifact, &1))
      |> Enum.flat_map(fn {entry_path, value} ->
        entries.(entry_path, inherit_fun.(value, artifact))
      end)
    end)
  end

  defp artifact_source(path, artifact, :artifact), do: {"#{path}", artifact}

  defp artifact_source(path, artifact, [_ | _] = field_path),
    do: {"#{path}.#{Enum.join(field_path, ".")}", get_in(artifact, field_path)}

  defp artifact_source(path, artifact, field),
    do: {"#{path}.#{field}", Map.get(artifact, field)}

  defp review_reports(_refresh, _source_result_artifacts_fun, _inherit_fun, nil, _build_entries),
    do: []

  defp review_reports(refresh, source_result_artifacts_fun, inherit_fun, review, build_entries) do
    Enum.flat_map(@review_artifacts, fn {source_key, artifact_key} ->
      builder = fn path, container -> review.(artifact_key, path, container) end

      CollectionReviewArtifactTraversal.reports(
        refresh,
        source_result_artifacts_fun,
        inherit_fun,
        fn path, value -> build_entries.(path, value, builder) end,
        source_key,
        artifact_key
      )
    end)
  end

  defp review_row?("operator_review_package", row, review_type, _import_action),
    do: row["review_type"] == review_type

  defp review_row?("cadence_import_manifest", row, review_type, import_action),
    do: row["source_review_type"] == review_type or row["import_action"] == import_action

  defp embedded_row(_row, []), do: %{}

  defp embedded_row(row, [key | keys]) do
    cond do
      is_map(row[key]) -> row[key]
      is_map(get_in(row, ["source_review_row", key])) -> get_in(row, ["source_review_row", key])
      true -> embedded_row(row, keys)
    end
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)
end
