defmodule OrbitalDynamics.CandidateRefresh.SourceReports.Collection do
  @moduledoc false

  # The collection engine behind every source report family. A family finds
  # its raw reports in three places, collected in this order:
  #
  #   * direct paths: its keys under `accepted_planning_state.`, then
  #     `mission_state.`, then the refresh root (`direct_paths/1`), or an
  #     explicit path list;
  #   * source result artifacts (`result_artifacts/1`): the artifact itself
  #     and named fields or field paths, each inheriting the artifact's trust
  #     boundary (`:artifact_as_is` takes the artifact without inheriting);
  #   * operator review packages and cadence import manifests, direct and
  #     inside result artifacts, whose rows a family rebuilds into reports
  #     (`review_rows/5`, `review_row/4`, `review_report/7`).
  #
  # Entries are `{path, report}`; list values are expanded with `[index]`
  # paths. `reports/4` runs a whole family declared as options; families
  # with an extra source compose the same steps.
  #
  # Encodings (`encode/2`) are not interchangeable: `:maps` turns keyword
  # lists into maps (ValueEncoding.stringify_keys/1), `:lists` keeps them as
  # lists (ValueEncoding.stringify_keys_preserving_lists/1) and `:string_keys`
  # keeps them too but converts map keys with to_string/1 (so `nil` keys
  # become `""` and non-chardata keys raise). Each encoding is idempotent
  # except `:string_keys` (a map inside a tuple keeps its keys on the first
  # pass), so the families that re-encode keep doing so.

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @review_kinds ["operator_review_package", "cadence_import_manifest"]

  ## A whole family

  @doc """
  A family's reports, kept by `:report?` and encoded. Options:

    * `:direct` - direct paths (see `direct_paths/1`);
    * `:mission_state_copies` - `:keep` (default) or `:drop` (mission state
      reports equal to the root report of the same key);
    * `:entries` - `(path, value) -> entries` for direct and artifact values,
      or an encoding for `report_entries/4` with `:report?`;
    * `:result_artifact` - the fields each result artifact contributes (see
      `result_artifact_entries/6`);
    * `:review` - `(kind, path, container) -> entry | entries | nil` for each
      review package or import manifest map, or `nil` (default);
    * `:review_build_order` - see `review_entries/5`;
    * `:keyword_lists` - `:maps` (default) or `:lists`: the encoding of
      result artifacts, review artifacts and collected reports;
    * `:report?` - the final report predicate.
  """
  def reports(refresh, result_artifacts_fun, inherit_fun, family) do
    report? = Keyword.fetch!(family, :report?)
    keyword_lists = Keyword.get(family, :keyword_lists, :maps)

    entries =
      case Keyword.fetch!(family, :entries) do
        encoding when is_atom(encoding) -> &report_entries(&1, &2, encoding, report?)
        entries -> entries
      end

    refresh
    |> direct_entries(
      Keyword.fetch!(family, :direct),
      entries,
      Keyword.get(family, :mission_state_copies, :keep)
    )
    |> Kernel.++(
      result_artifact_entries(
        refresh,
        result_artifacts_fun,
        inherit_fun,
        Keyword.fetch!(family, :result_artifact),
        entries,
        keyword_lists
      )
    )
    |> Kernel.++(
      review_entries(
        refresh,
        result_artifacts_fun,
        inherit_fun,
        Keyword.get(family, :review),
        build_order: Keyword.get(family, :review_build_order, :result_artifacts_first),
        keyword_lists: keyword_lists
      )
    )
    |> collect(report?, keyword_lists)
  end

  @doc "Keeps the entries whose report passes `report?`, encoded."
  def collect(entries, report?, encoding \\ :maps) do
    entries
    |> Enum.filter(fn {_path, report} -> report?.(report) end)
    |> Enum.map(fn {path, report} -> {path, encode(report, encoding)} end)
  end

  ## Direct paths

  @doc "Each key below accepted planning state, then mission state, then the root."
  def direct_paths(keys) do
    for prefix <- ["accepted_planning_state.", "mission_state.", ""],
        key <- keys,
        do: prefix <> key
  end

  @doc "`{path, value}` for each dotted path: `get_in/2` below a top-level key, `Map.get/2` for one."
  def direct_sources(refresh, paths) do
    Enum.map(paths, fn path ->
      case String.split(path, ".") do
        [key] -> {path, Map.get(refresh, key)}
        keys -> {path, get_in(refresh, keys)}
      end
    end)
  end

  @doc """
  The entries of the values at `paths`; with `:drop`, mission state reports
  equal (key-stringified, keyword lists kept) to the root report of the same
  key are dropped first.
  """
  def direct_entries(refresh, paths, entries, mission_state_copies \\ :keep) do
    refresh
    |> direct_sources(paths)
    |> mission_state_copies(mission_state_copies)
    |> Enum.flat_map(fn {path, value} -> entries.(path, value) end)
  end

  defp mission_state_copies(sources, :keep), do: sources

  defp mission_state_copies(sources, :drop) do
    root_reports =
      sources
      |> Enum.reject(fn {path, _report} -> String.starts_with?(path, "mission_state.") end)
      |> Map.new(fn {path, report} -> {path, encode(report, :lists)} end)

    Enum.reject(sources, fn
      {"mission_state." <> root_path, %{} = report} ->
        Map.get(root_reports, root_path) == encode(report, :lists)

      {_path, _report} ->
        false
    end)
  end

  ## Entries

  @doc """
  Entries of a map or a (nested) list of maps, list elements at `[index]`
  paths: `builder.(path, map)` returns an entry, a list of entries or `nil`.
  """
  def entries(path, values, builder) when is_list(values) do
    values
    |> Enum.with_index()
    |> Enum.flat_map(fn {value, index} -> entries("#{path}[#{index}]", value, builder) end)
  end

  def entries(path, %{} = value, builder), do: map_entries(path, value, builder)
  def entries(_path, _value, _builder), do: []

  @doc "Like `entries/3` for a single map: lists are not expanded."
  def map_entries(path, %{} = value, builder), do: path |> builder.(value) |> built_entries()
  def map_entries(_path, _value, _builder), do: []

  defp built_entries({_path, %{}} = entry), do: [entry]
  defp built_entries(entries) when is_list(entries), do: Enum.filter(entries, &entry?/1)
  defp built_entries(_entry), do: []

  defp entry?({_path, %{}}), do: true
  defp entry?(_entry), do: false

  @doc "The encoded report in `value` when it passes `report?`."
  def report_entry(path, value, encoding, report?) do
    report = encode(value, encoding)

    if report?.(report) do
      {path, report}
    end
  end

  @doc "`entries/3` of `report_entry/4`."
  def report_entries(path, value, encoding, report?),
    do: entries(path, value, &report_entry(&1, &2, encoding, report?))

  ## Result artifacts

  @doc "The refresh's source result artifacts as `{path, artifact}`, artifacts (always maps) encoded with `:maps`."
  def result_artifacts(refresh) do
    direct_entries(
      refresh,
      direct_paths(["source_result_artifact", "result_artifact"]),
      fn path, artifact_or_artifacts ->
        entries(path, artifact_or_artifacts, fn entry_path, artifact ->
          {entry_path, encode(artifact, :maps)}
        end)
      end
    )
  end

  @doc """
  Entries of what each result artifact (encoded) contributes, in `fields`
  order: `:artifact` (the artifact itself), `:artifact_as_is` (the artifact
  itself, not inheriting), a field or a field path. Every value but
  `:artifact_as_is` inherits the artifact's trust boundary through
  `inherit_fun`.
  """
  def result_artifact_entries(
        refresh,
        result_artifacts_fun,
        inherit_fun,
        fields,
        entries,
        encoding \\ :maps
      ) do
    refresh
    |> result_artifacts_fun.()
    |> Enum.flat_map(fn {path, artifact} ->
      artifact = encode(artifact, encoding)

      fields
      |> Enum.map(&artifact_source(path, artifact, &1))
      |> Enum.flat_map(fn
        {entry_path, value, :as_is} -> entries.(entry_path, value)
        {entry_path, value, :inherit} -> entries.(entry_path, inherit_fun.(value, artifact))
      end)
    end)
  end

  defp artifact_source(path, artifact, :artifact), do: {path, artifact, :inherit}
  defp artifact_source(path, artifact, :artifact_as_is), do: {path, artifact, :as_is}

  defp artifact_source(path, artifact, [_ | _] = field_path),
    do: {"#{path}.#{Enum.join(field_path, ".")}", get_in(artifact, field_path), :inherit}

  defp artifact_source(path, artifact, field),
    do: {"#{path}.#{field}", Map.get(artifact, field), :inherit}

  ## Operator review packages and cadence import manifests

  @doc """
  Entries `review` builds from each review package, then each import
  manifest: `review.(kind, path, container)` for every map found directly
  (`source_<kind>` and `<kind>`, see `direct_paths/1`) and in result artifacts
  (the artifact itself and its `<kind>` field). Direct entries come first;
  `build_order:` says which are built first (`:result_artifacts_first`, the
  default, or `:direct_first`), which decides the error raised when both
  fail. `keyword_lists:` encodes the result artifacts (`:maps` by default).
  """
  def review_entries(refresh, result_artifacts_fun, inherit_fun, review, opts \\ [])

  def review_entries(_refresh, _result_artifacts_fun, _inherit_fun, nil, _opts), do: []

  def review_entries(refresh, result_artifacts_fun, inherit_fun, review, opts) do
    build_order = Keyword.get(opts, :build_order, :result_artifacts_first)
    encoding = Keyword.get(opts, :keyword_lists, :maps)

    Enum.flat_map(@review_kinds, fn kind ->
      entries = fn path, value -> entries(path, value, &review.(kind, &1, &2)) end
      direct = fn -> direct_entries(refresh, direct_paths(["source_" <> kind, kind]), entries) end

      artifacts = fn ->
        result_artifact_entries(
          refresh,
          result_artifacts_fun,
          inherit_fun,
          [:artifact, kind],
          entries,
          encoding
        )
      end

      case build_order do
        :direct_first ->
          direct_entries = direct.()
          direct_entries ++ artifacts.()

        :result_artifacts_first ->
          artifact_entries = artifacts.()
          direct.() ++ artifact_entries
      end
    end)
  end

  @doc """
  The rows of a review container (`kind`) of `{review_type, import_action}`,
  encoded: package rows match on `review_type`, manifest rows on
  `source_review_type` or `import_action`.
  """
  def matching_review_rows(container, kind, {review_type, import_action}, encoding \\ :lists) do
    container
    |> Map.get("rows", [])
    |> Enum.map(&encode(&1, encoding))
    |> Enum.filter(&review_row?(&1, kind, review_type, import_action))
  end

  @doc "`matching_review_rows/4` rebuilt by `row_fun`, `nil`s dropped."
  def review_rows(container, kind, review_types, row_fun, encoding \\ :lists) do
    container
    |> matching_review_rows(kind, review_types, encoding)
    |> Enum.map(row_fun)
    |> Enum.reject(&is_nil/1)
  end

  defp review_row?(row, "operator_review_package", review_type, _import_action),
    do: row["review_type"] == review_type

  defp review_row?(row, "cadence_import_manifest", review_type, import_action),
    do: row["source_review_type"] == review_type or row["import_action"] == import_action

  @doc """
  The report a review container rebuilds from its `{review_type,
  import_action, rows_key}` rows (container and rows encoded, rows rebuilt by
  `row_fun`): `report_fun.(path, source, rows, container)` with path
  `<path>.rows.<rows_key>` and source `<kind>.rows.<rows_key>`; `nil`
  without rows.
  """
  def review_report(kind, path, container, review, row_fun, report_fun, encoding \\ :lists) do
    {review_type, import_action, rows_key} = review
    container = encode(container, encoding)

    rows_report(
      "#{path}.rows.#{rows_key}",
      "#{kind}.rows.#{rows_key}",
      review_rows(container, kind, {review_type, import_action}, row_fun, encoding),
      container,
      report_fun
    )
  end

  @doc "`report_fun.(path, source, rows, container)`, or `nil` without rows."
  def rows_report(_path, _source, [], _container, _report_fun), do: nil

  def rows_report(path, source, rows, container, report_fun),
    do: report_fun.(path, source, rows, container)

  @doc """
  A review or import row with the family row it embeds (see `embedded_row/2`,
  encoded) merged in and `defaults` (`{key, value}`) filled, `nil`s dropped.
  """
  def review_row(%{} = row, embedded_keys, defaults, encoding \\ :lists) do
    embedded = row |> embedded_row(embedded_keys) |> encode(encoding)

    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded)
    |> then(&Enum.reduce(defaults, &1, fn {key, value}, acc -> Map.put_new(acc, key, value) end))
    |> compact_map()
  end

  @doc "The first of `keys` that is a map on the row or its `source_review_row`; `%{}` when none is."
  def embedded_row(_row, []), do: %{}

  def embedded_row(row, [key | keys]) do
    cond do
      is_map(row[key]) -> row[key]
      is_map(get_in(row, ["source_review_row", key])) -> get_in(row, ["source_review_row", key])
      true -> embedded_row(row, keys)
    end
  end

  @doc """
  The whole reports review rows embed under `key`: a row's source review
  row's before the row's own (unlike `embedded_row/2`).
  """
  def embedded_reports(rows, key) do
    rows
    |> Enum.map(fn row ->
      cond do
        is_map(get_in(row, ["source_review_row", key])) -> get_in(row, ["source_review_row", key])
        is_map(row[key]) -> row[key]
        true -> nil
      end
    end)
    |> Enum.reject(&is_nil/1)
  end

  @doc "Rebuilt report fields with the review container's provenance and trust boundary, `nil`s dropped."
  def with_review_provenance(fields, container, encoding \\ :lists) do
    fields
    |> maybe_put("provenance", Map.get(container, "provenance"))
    |> maybe_put("trust_boundary", trust_boundary(container, encoding))
    |> compact_map()
  end

  ## Trust boundaries

  @doc "An artifact's own trust boundary, else its provenance, metadata or assumptions one."
  def trust_boundary(artifact) do
    Map.get(artifact, "trust_boundary") ||
      get_in(artifact, ["provenance", "trust_boundary"]) ||
      get_in(artifact, ["metadata", "trust_boundary"]) ||
      get_in(artifact, ["assumptions", "trust_boundary"])
  end

  @doc "`trust_boundary/1` of the encoded artifact."
  def trust_boundary(artifact, encoding), do: artifact |> encode(encoding) |> trust_boundary()

  @doc """
  The report (keyword lists kept) with the artifact's trust boundary put in
  its provenance, unless it has none or the report already carries one.
  """
  def inherit_trust_boundary(%{} = report, %{} = artifact) do
    report = encode(report, :lists)
    trust_boundary = trust_boundary(artifact, :lists)

    if trust_boundary in [nil, ""] or
         OperationalFeedback.source_timeline_feedback_trust_boundaries(report) != [] do
      report
    else
      encoded_trust_boundary = ValueEncoding.encode_value_preserving_lists(trust_boundary)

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

  ## Values

  @doc "Counts of the rows' `field` values as they are; `nil` when there are none."
  def count_values(rows, field), do: rows |> Enum.map(&Map.get(&1, field)) |> frequencies()

  @doc "Counts of the rows' normalized `field` values; `nil` when there are none."
  def count_tokens(rows, field, normalize \\ &normalized_token/1),
    do: rows |> Enum.map(&normalize.(Map.get(&1, field))) |> frequencies()

  @doc "Frequencies of the values but `nil` and `\"\"`; `nil` when there are none."
  def frequencies(values) do
    values
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  @doc "An encoded value trimmed, downcased and snake_cased (`nil` stays `nil`)."
  def normalized_token(value) do
    case ValueEncoding.encode_value_preserving_lists(value) do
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

  @doc "`report[\"key\"] || report[:key]`."
  def field(report, key) when is_atom(key),
    do: Map.get(report, Atom.to_string(key)) || Map.get(report, key)

  def maybe_put(map, _key, nil), do: map
  def maybe_put(map, key, value), do: Map.put(map, key, value)

  ## Encodings

  @doc "Keys stringified and atoms encoded, keyword lists as `:maps` or `:lists`, or `:string_keys`."
  def encode(value, :maps), do: ValueEncoding.stringify_keys(value)
  def encode(value, :lists), do: ValueEncoding.stringify_keys_preserving_lists(value)

  def encode(%_struct{} = struct, :string_keys),
    do: struct |> Map.from_struct() |> encode(:string_keys)

  def encode(%{} = map, :string_keys) do
    map
    |> Enum.map(fn {key, value} -> {to_string(key), encode(value, :string_keys)} end)
    |> Map.new()
  end

  def encode(values, :string_keys) when is_list(values),
    do: Enum.map(values, &encode(&1, :string_keys))

  def encode(value, :string_keys), do: ValueEncoding.encode_value_preserving_lists(value)
end
