defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ReportCollection do
  @moduledoc false

  # Collection steps shared by the readiness, validation, candidate outcome,
  # objective, score term, resource and provider counteroffer report families.
  #
  # A family's reports live under a `source_` key and a plain key in six direct
  # places (accepted planning state, mission state and the refresh root), and
  # inside each source result artifact (the artifact itself plus named fields).
  # Review-backed families also rebuild reports from the rows of operator review
  # packages and cadence import manifests. Entry functions take `(path, value)`
  # and return `{path, report}` entries.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @review_keys %{
    operator_review: {"source_operator_review_package", "operator_review_package"},
    cadence_import: {"source_cadence_import_manifest", "cadence_import_manifest"}
  }

  @doc "The six direct paths of `source_key` and `key`, in lookup order."
  def direct_paths(source_key, key) do
    for prefix <- ["accepted_planning_state.", "mission_state.", ""],
        report_key <- [source_key, key],
        do: prefix <> report_key
  end

  @doc """
  `{path, value}` for each dotted direct path: `get_in/2` below a top-level
  key, `Map.get/2` for a top-level key.
  """
  def direct_sources(refresh, paths) do
    Enum.map(paths, fn path ->
      case String.split(path, ".") do
        [key] -> {path, Map.get(refresh, key)}
        keys -> {path, get_in(refresh, keys)}
      end
    end)
  end

  def direct_reports(refresh, paths, entries) do
    refresh
    |> direct_sources(paths)
    |> Enum.flat_map(fn {path, value} -> entries.(path, value) end)
  end

  @doc """
  Entries of each source result artifact's `fields` (`:artifact` for the
  artifact itself), keys stringified with keyword lists as maps, each value
  inheriting the artifact's trust boundary.
  """
  def artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        fields,
        entries
      ) do
    refresh
    |> source_result_artifacts_fun.()
    |> Enum.flat_map(fn {path, artifact} ->
      artifact = stringify_keys(artifact)

      fields
      |> Enum.map(fn
        :artifact -> {"#{path}", artifact}
        field -> {"#{path}.#{field}", Map.get(artifact, field)}
      end)
      |> Enum.flat_map(fn {entry_path, value} ->
        entries.(entry_path, inherit_result_artifact_trust_boundary_fun.(value, artifact))
      end)
    end)
  end

  @doc """
  Review artifact entries: direct `source_key`/`artifact_key` entries, then each
  source result artifact and its `artifact_key` field. The artifact entries are
  built first.
  """
  def review_artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        entries,
        source_key,
        artifact_key
      ) do
    embedded =
      artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        [:artifact, artifact_key],
        entries
      )

    direct_reports(refresh, direct_paths(source_key, artifact_key), entries) ++ embedded
  end

  @doc """
  Review artifact entries built by each of `reviews`, in order: a keyword list
  mapping `:operator_review` / `:cadence_import` to a builder called with each
  review package or import manifest map as `(path, package)`.
  """
  def review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        reviews
      ) do
    Enum.flat_map(reviews, fn {review, builder} ->
      {source_key, artifact_key} = Map.fetch!(@review_keys, review)

      review_artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        fn path, value -> EntryFallbacks.entries(path, value, builder) end,
        source_key,
        artifact_key
      )
    end)
  end

  @doc "Keeps the entries whose report passes `report?`, keys stringified (keyword lists as maps)."
  def collect(entries, report?) do
    entries
    |> Enum.filter(fn {_path, report} -> report?.(report) end)
    |> Enum.map(fn {path, report} -> {path, stringify_keys(report)} end)
  end

  @doc """
  A whole family: direct entries, result artifact entries (the artifact,
  `source_key` and `key`), then `reviews` entries (see `review_reports/4`),
  kept by `report?`.
  """
  def reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        {source_key, key},
        report?,
        reviews \\ []
      ) do
    entries = fn path, value -> report_entries(path, value, report?) end

    refresh
    |> direct_reports(direct_paths(source_key, key), entries)
    |> Kernel.++(
      artifact_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        [:artifact, source_key, key],
        entries
      )
    )
    |> Kernel.++(
      review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun,
        reviews
      )
    )
    |> collect(report?)
  end

  @doc "Entries of a report or list of reports, keys stringified (keyword lists kept), kept by `report?`."
  def report_entries(path, value, report?) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = stringify_keys_preserving_lists(entry_value)

      if report?.(report) do
        {entry_path, report}
      end
    end)
  end

  @doc "A review artifact's trust boundary: its own, else its provenance, metadata or assumptions one."
  def trust_boundary(artifact) do
    Map.get(artifact, "trust_boundary") ||
      get_in(artifact, ["provenance", "trust_boundary"]) ||
      get_in(artifact, ["metadata", "trust_boundary"]) ||
      get_in(artifact, ["assumptions", "trust_boundary"])
  end

  def maybe_put(map, _key, nil), do: map
  def maybe_put(map, key, value), do: Map.put(map, key, value)

  @doc "Stringifies keys and atoms; keyword lists become maps."
  def stringify_keys(value), do: ValueEncoding.stringify_keys(value)

  @doc "Stringifies keys and atoms; keyword lists stay lists."
  def stringify_keys_preserving_lists(value),
    do: ValueEncoding.stringify_keys_preserving_lists(value)

  @doc "`report[\"key\"] || report[:key]`."
  def field(report, key) when is_atom(key),
    do: Map.get(report, Atom.to_string(key)) || Map.get(report, key)
end
