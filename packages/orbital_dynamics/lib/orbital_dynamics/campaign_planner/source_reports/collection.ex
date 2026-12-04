defmodule OrbitalDynamics.CampaignPlanner.SourceReports.Collection do
  @moduledoc false

  # The collection steps behind the planner's source report families. A
  # family finds its reports in a mission state or prior plan ("container"):
  #
  #   * directly, under its keys (`direct/3`, lists expanded at `[index]`
  #     paths, or `direct_maps/3`, single maps only);
  #   * in the container's result artifacts (`result_artifacts/2`): reports
  #     embedded under its keys (`embedded/3`, `embedded_by_key/3`,
  #     `inherited/3`) or the artifact itself when it is one
  #     (`typed_or_embedded/5`), inheriting the artifact's trust boundary.
  #
  # Entries are `{report, source_path}`, reports key-stringified
  # (ValueEncoding.stringify_keys/1, idempotent). Steps take the container as
  # given: families pass `stringified/1` (nil becomes `%{}`, atom keys are
  # found), `top_level_string_keys/1` or the raw container (where a raw
  # non-map raises BadMapError), and keep their evaluation order with `++`.
  #
  # Unlike CandidateRefresh.SourceReports.Collection (`{path, report}`
  # entries, accepted planning state paths, trust boundaries put into
  # provenance), planner entries put an inherited trust boundary at the top
  # level and count a `result_artifact.v1` container as its own artifact.

  alias OrbitalDynamics.CampaignPlanner.ValueEncoding

  ## Containers

  @doc "The container key-stringified, `nil` as `%{}`."
  def stringified(container), do: ValueEncoding.stringify_keys(container || %{})

  @doc "The container key-stringified (`nil` stays `nil`)."
  def stringify(container), do: ValueEncoding.stringify_keys(container)

  @doc "A map's top-level keys converted with `to_string/1` (values as they are); `%{}` for anything else."
  def top_level_string_keys(%{} = map),
    do: Map.new(map, fn {key, value} -> {to_string(key), value} end)

  def top_level_string_keys(_value), do: %{}

  ## Direct reports

  @doc """
  `entries/2` of each field's value: a field is a key (path
  `<prefix>.<key>`) or `{key, path}`.
  """
  def direct(container, prefix, fields) do
    Enum.flat_map(fields, fn field ->
      {key, path} = field_path(prefix, field)
      entries(Map.get(container, key), path)
    end)
  end

  @doc "Like `direct/3`, keeping only values that are single maps (lists are not expanded)."
  def direct_maps(container, prefix, fields) do
    Enum.flat_map(fields, fn field ->
      {key, path} = field_path(prefix, field)

      case Map.get(container, key) do
        %{} = report -> [{ValueEncoding.stringify_keys(report), path}]
        _report -> []
      end
    end)
  end

  @doc "Like `direct/3` with `artifact_entries/2` (nested lists are not expanded)."
  def direct_artifacts(container, prefix, keys) do
    Enum.flat_map(keys, &artifact_entries(Map.get(container, &1), "#{prefix}.#{&1}"))
  end

  defp field_path(_prefix, {key, path}), do: {key, path}
  defp field_path(prefix, key), do: {key, "#{prefix}.#{key}"}

  @doc "A map, or the maps of a (nested) list at `[index]` paths, key-stringified."
  def entries(nil, _path), do: []

  def entries(values, path) when is_list(values) do
    values
    |> Enum.with_index()
    |> Enum.flat_map(fn {value, index} -> entries(value, "#{path}[#{index}]") end)
  end

  def entries(%{} = report, path), do: [{ValueEncoding.stringify_keys(report), path}]
  def entries(_value, _path), do: []

  @doc "A map, or the maps directly in a list at `[index]` paths (nested lists are not expanded)."
  def artifact_entries(artifacts, path) when is_list(artifacts) do
    artifacts
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%{} = artifact, index} -> [{ValueEncoding.stringify_keys(artifact), "#{path}[#{index}]"}]
      {_artifact, _index} -> []
    end)
  end

  def artifact_entries(%{} = artifact, path), do: [{ValueEncoding.stringify_keys(artifact), path}]
  def artifact_entries(_artifact, _path), do: []

  ## Result artifacts

  @doc """
  The container's `source_result_artifact` and `result_artifact` (maps or
  lists of maps), then the container itself when it is a
  `result_artifact.v1`, as `{artifact, source_path}`.
  """
  def result_artifacts(container, prefix) do
    [
      {Map.get(container, "source_result_artifact"), "#{prefix}.source_result_artifact"},
      {Map.get(container, "result_artifact"), "#{prefix}.result_artifact"},
      {if(Map.get(container, "schema_contract") == "result_artifact.v1", do: container), prefix}
    ]
    |> Enum.flat_map(fn {artifacts, path} -> artifact_entries(artifacts, path) end)
  end

  @doc "Reports embedded under `keys` in each result artifact, artifact by artifact."
  def embedded(container, prefix, keys, path_suffix \\ "") do
    container
    |> result_artifacts(prefix)
    |> Enum.flat_map(fn {artifact, path} ->
      artifact_reports(artifact, path, keys, path_suffix)
    end)
  end

  @doc "Like `embedded/3`, key by key."
  def embedded_by_key(container, prefix, keys),
    do: Enum.flat_map(keys, &embedded(container, prefix, [&1]))

  @doc """
  Like `embedded/3` for single maps (lists are not expanded), artifacts
  key-stringified again.
  """
  def inherited(container, prefix, keys) do
    container
    |> result_artifacts(prefix)
    |> Enum.flat_map(fn {artifact, path} ->
      artifact = ValueEncoding.stringify_keys(artifact || %{})

      Enum.flat_map(keys, fn key ->
        case Map.get(artifact, key) do
          %{} = report ->
            [{report |> ValueEncoding.stringify_keys() |> inherit(artifact), "#{path}.#{key}"}]

          _report ->
            []
        end
      end)
    end)
  end

  @doc """
  The entries `entries_fun.(artifact, path)` finds in each result artifact
  (`{artifact, path}`, key-stringified again with `stringify_keys`), each
  inheriting the artifact's trust boundary.
  """
  def inherited_entries(artifacts, stringify_keys, entries_fun) do
    Enum.flat_map(artifacts, fn {artifact, path} ->
      artifact = stringify_keys.(artifact || %{})

      artifact
      |> entries_fun.(path)
      |> Enum.map(fn {entry, entry_path} -> {inherit(entry, artifact), entry_path} end)
    end)
  end

  @doc """
  Each result artifact whose schema contract is `contract` itself (with its
  own trust boundary inherited when `inherit_self: true`), else the reports
  embedded under `keys`; `transform:` applies to every report.
  """
  def typed_or_embedded(container, prefix, contract, keys, opts \\ []) do
    transform = Keyword.get(opts, :transform, & &1)

    container
    |> result_artifacts(prefix)
    |> Enum.flat_map(fn {artifact, path} ->
      artifact
      |> typed_or_embedded_reports(path, contract, keys, opts)
      |> Enum.map(fn {report, report_path} -> {transform.(report), report_path} end)
    end)
  end

  @doc "`typed_or_embedded/5` for one (key-stringified) artifact."
  def typed_or_embedded_reports(artifact, path, contract, keys, opts \\ []) do
    artifact = ValueEncoding.stringify_keys(artifact)

    cond do
      artifact["schema_contract"] != contract -> artifact_reports(artifact, path, keys)
      Keyword.get(opts, :inherit_self, false) -> [{inherit(artifact, artifact), path}]
      true -> [{artifact, path}]
    end
  end

  @doc "The reports an artifact embeds under `keys`, at `<path>.<key><path_suffix>`."
  def artifact_reports(artifact, path, keys, path_suffix \\ "") do
    Enum.flat_map(keys, fn key ->
      embedded_entries(Map.get(artifact, key), artifact, "#{path}.#{key}#{path_suffix}")
    end)
  end

  @doc "`entries/2` of embedded reports, each inheriting the artifact's trust boundary."
  def embedded_entries(reports, artifact, path) when is_list(reports) do
    reports
    |> Enum.with_index()
    |> Enum.flat_map(fn {report, index} ->
      embedded_entries(report, artifact, "#{path}[#{index}]")
    end)
  end

  def embedded_entries(%{} = report, artifact, path),
    do: [{report |> ValueEncoding.stringify_keys() |> inherit(artifact), path}]

  def embedded_entries(_report, _artifact, _path), do: []

  @doc """
  The report with a top-level trust boundary: its own or its provenance's,
  else the artifact's own, provenance or metadata one; unchanged when that
  is `nil` or `""`.
  """
  def inherit(report, artifact) do
    trust_boundary =
      Map.get(report, "trust_boundary") ||
        get_in(report, ["provenance", "trust_boundary"]) ||
        Map.get(artifact, "trust_boundary") ||
        get_in(artifact, ["provenance", "trust_boundary"]) ||
        get_in(artifact, ["metadata", "trust_boundary"])

    if trust_boundary in [nil, ""] do
      report
    else
      Map.put_new(report, "trust_boundary", trust_boundary)
    end
  end

  ## Composition

  @doc "The direct entries, or `fallback.()` when there are none."
  def or_else([], fallback), do: fallback.()
  def or_else(entries, _fallback), do: entries

  @doc "The reports of the entries: `nil`, the one report or the list."
  def report_or_reports(entries) do
    entries
    |> List.wrap()
    |> Enum.map(fn {report, _path} -> ValueEncoding.stringify_keys(report) end)
    |> case do
      [] -> nil
      [report] -> report
      reports -> reports
    end
  end

  @doc "`report_or_reports/1` of each collector's entries for the container, by input key."
  def candidate_refresh_inputs(container, collectors) do
    Map.new(collectors, fn {key, collector} -> {key, report_or_reports(collector.(container))} end)
  end
end
