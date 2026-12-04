defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection do
  @moduledoc false

  # Shared collection traversal for the timeline, operational-timeline and
  # command/maneuver report families.
  #
  # A family finds its raw reports in four places:
  #
  #   * direct keys under `accepted_planning_state.`, `mission_state.` and the
  #     refresh root (`direct_sources/2`, `direct_entries/3`);
  #   * result artifacts, either the artifact itself plus nested report keys
  #     (`nested_entries/5`) or every source inheriting the artifact's trust
  #     boundary (`inherited_entries/5`);
  #   * operator review packages and cadence import manifests, found directly
  #     and embedded in result artifacts (`review_reports/5`), whose rows are
  #     filtered by review type (`review_rows/5`) and rebuilt into reports
  #     (`rows_report/6`).
  #
  # Three key encodings are in use and are not interchangeable:
  #
  #   * `stringify_keys/1` turns keyword lists into maps;
  #   * `stringify_keys_preserving_lists/1` keeps keyword lists as lists;
  #   * `stringify_keys_with_string_keys/1` keeps lists like the previous one
  #     but converts map keys with `to_string/1` (so `nil` keys become `""`
  #     and non-chardata keys raise).

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EmbeddedRowFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @review_kinds ["operator_review_package", "cadence_import_manifest"]

  ## Encodings

  defdelegate stringify_keys(value), to: ValueEncoding
  defdelegate stringify_keys_preserving_lists(value), to: ValueEncoding
  defdelegate encode_value_preserving_lists(value), to: ValueEncoding

  def stringify_keys_with_string_keys(%_struct{} = struct),
    do: struct |> Map.from_struct() |> stringify_keys_with_string_keys()

  def stringify_keys_with_string_keys(%{} = map) do
    map
    |> Enum.map(fn {key, value} -> {to_string(key), stringify_keys_with_string_keys(value)} end)
    |> Map.new()
  end

  def stringify_keys_with_string_keys(values) when is_list(values),
    do: Enum.map(values, &stringify_keys_with_string_keys/1)

  def stringify_keys_with_string_keys(value), do: encode_value_preserving_lists(value)

  ## Direct sources

  def direct_sources(refresh, keys) do
    Enum.map(keys, fn key ->
      {"accepted_planning_state.#{key}", get_in(refresh, ["accepted_planning_state", key])}
    end) ++
      Enum.map(keys, fn key ->
        {"mission_state.#{key}", get_in(refresh, ["mission_state", key])}
      end) ++
      Enum.map(keys, fn key -> {key, Map.get(refresh, key)} end)
  end

  def direct_entries(refresh, keys, entries_fun) do
    refresh
    |> direct_sources(keys)
    |> flat_map_entries(entries_fun)
  end

  def flat_map_entries(sources, entries_fun) do
    Enum.flat_map(sources, fn {path, value} -> entries_fun.(path, value) end)
  end

  def reject_root_shadowed_mission_state_reports(sources) do
    root_reports =
      sources
      |> Enum.reject(fn {path, _report} -> String.starts_with?(path, "mission_state.") end)
      |> Map.new(fn {path, report} -> {path, stringify_keys_preserving_lists(report)} end)

    Enum.reject(sources, fn
      {"mission_state." <> root_path, %{} = report} ->
        Map.get(root_reports, root_path) == stringify_keys_preserving_lists(report)

      {_path, _report} ->
        false
    end)
  end

  ## Entries

  def entries(path, value, encode, accept?) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = encode.(entry_value)

      if accept?.(report) do
        {entry_path, report}
      end
    end)
  end

  def accepted_reports(entries, accept?, encode) do
    entries
    |> Enum.filter(fn {_path, report} -> accept?.(report) end)
    |> Enum.map(fn {path, report} -> {path, encode.(report)} end)
  end

  ## Result artifacts

  # The (already encoded) artifact itself, then each nested key inheriting the
  # artifact's trust boundary.
  def nested_entries(path, artifact, keys, entries_fun, inherit_fun) do
    exact = entries_fun.(path, artifact)

    nested =
      path
      |> nested_sources(artifact, keys)
      |> Enum.flat_map(fn {entry_path, value} ->
        entries_fun.(entry_path, inherit_fun.(value, artifact))
      end)

    exact ++ nested
  end

  # The (already encoded) artifact itself and each nested key, all inheriting
  # the artifact's trust boundary.
  def inherited_entries(path, artifact, keys, entries_fun, inherit_fun) do
    [{"#{path}", artifact} | nested_sources(path, artifact, keys)]
    |> Enum.flat_map(fn {entry_path, value} ->
      entries_fun.(entry_path, inherit_fun.(value, artifact))
    end)
  end

  defp nested_sources(path, artifact, keys) do
    Enum.map(keys, fn key -> {"#{path}.#{key}", Map.get(artifact, key)} end)
  end

  ## Operator review packages and cadence import manifests

  # Direct and result-artifact-embedded review packages, then import manifests.
  # `entries_fun` receives `(path, value, kind)`.
  def review_reports(refresh, source_result_artifacts_fun, inherit_fun, encode, entries_fun) do
    Enum.flat_map(@review_kinds, fn kind ->
      review_artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_fun,
        kind,
        &entries_fun.(&1, &2, kind),
        encode
      )
    end)
  end

  defp review_artifact_reports(
         refresh,
         source_result_artifacts_fun,
         inherit_fun,
         kind,
         entries_fun,
         encode
       ) do
    direct_entries(refresh, ["source_" <> kind, kind], entries_fun) ++
      (refresh
       |> source_result_artifacts_fun.()
       |> Enum.flat_map(fn {path, artifact} ->
         inherited_entries(path, encode.(artifact), [kind], entries_fun, inherit_fun)
       end))
  end

  # `review_types` is `{review_type, import_action}`: package rows match on
  # `review_type`, manifest rows on `source_review_type` or `import_action`.
  def review_rows(artifact, kind, review_types, encode, row_fun) do
    artifact
    |> matching_review_rows(kind, review_types, encode)
    |> Enum.map(row_fun)
    |> Enum.reject(&is_nil/1)
  end

  def matching_review_rows(artifact, kind, review_types, encode) do
    artifact
    |> Map.get("rows", [])
    |> Enum.map(encode)
    |> Enum.filter(&review_row?(&1, kind, review_types))
  end

  defp review_row?(row, "operator_review_package", {review_type, _import_action}),
    do: row["review_type"] == review_type

  defp review_row?(row, "cadence_import_manifest", {review_type, import_action}),
    do: row["source_review_type"] == review_type or row["import_action"] == import_action

  # A report rebuilt from preserved review rows; no report without rows.
  def rows_report(path, source, rows, artifact, fields_fun, encode) do
    report_fun = fn report_path, report_source, report_rows, report_artifact ->
      {report_path,
       rows_report_fields(report_source, report_rows, report_artifact, fields_fun, encode)}
    end

    EmbeddedRowFallbacks.from_rows(path, source, rows, artifact, report_fun)
  end

  defp rows_report_fields(source, rows, artifact, fields_fun, encode) do
    source
    |> fields_fun.(rows)
    |> maybe_put("provenance", Map.get(artifact, "provenance"))
    |> maybe_put("trust_boundary", trust_boundary(artifact, encode))
    |> compact_map()
  end

  ## Report values

  def trust_boundary(artifact, encode) do
    artifact = encode.(artifact)

    Map.get(artifact, "trust_boundary") ||
      get_in(artifact, ["provenance", "trust_boundary"]) ||
      get_in(artifact, ["metadata", "trust_boundary"]) ||
      get_in(artifact, ["assumptions", "trust_boundary"])
  end

  def inherit_trust_boundary(%{} = report, %{} = artifact) do
    report = stringify_keys_preserving_lists(report)
    trust_boundary = trust_boundary(artifact, &stringify_keys_preserving_lists/1)

    if trust_boundary in [nil, ""] or
         OperationalFeedback.source_timeline_feedback_trust_boundaries(report) != [] do
      report
    else
      encoded_trust_boundary = encode_value_preserving_lists(trust_boundary)

      Map.update(
        report,
        "provenance",
        %{"trust_boundary" => encoded_trust_boundary},
        fn
          %{} = provenance -> Map.put_new(provenance, "trust_boundary", encoded_trust_boundary)
          _provenance -> %{"trust_boundary" => encoded_trust_boundary}
        end
      )
    end
  end

  def count_rows(rows, field) do
    rows
    |> Enum.map(&Map.get(&1, field))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  def duplicate_timeline_identity_row?(row) do
    row["timeline_identity_collision"] == true or
      row["duplicate_timeline_identity_scope"] in [
        "source",
        "replacement",
        "source_and_replacement"
      ]
  end

  def maybe_put(map, _key, nil), do: map
  def maybe_put(map, key, value), do: Map.put(map, key, value)
end
