defmodule Orbital.Lineage.Collect do
  @moduledoc """
  The collection engine: finds the raw reports of one family inside a container map.

  A container (a candidate-refresh request, a mission state, a prior plan, ...) carries the
  reports of a family in up to three places, collected in this order:

    1. **direct keys** - the family's keys in each scope of the container (see
       `Orbital.Lineage.Profile`), then in the container itself;
    2. **wrapping artifacts** - the container's artifacts (`Profile.artifact_keys`, and the
       container itself when it is one): the artifact as a report, or named fields or field
       paths of it. Every report found inside an artifact inherits the artifact's trust boundary
       through `Profile.inherit`;
    3. **review containers** - packages and manifests (`Profile.container_kinds`) found directly
       and inside wrapping artifacts, whose rows the family rebuilds into a report.

  Every result is an entry `{path, report}` (one tuple order everywhere), `path` being the
  dotted location (`mission_state.link_capacity_report[1]`), reports encoded by
  `Orbital.Artifact.Encoding.encode_value/1`. List values are expanded at `[index]` paths.

  ## Family declaration

  `reports/3` takes a declaration map:

    * `:direct` - the keys looked up per scope (`["link_capacity_report", ...]`),
      `{:groups, [keys, ...]}` (each group looked up per scope in turn), or
      `{:paths, [dotted path]}` for explicit paths;
    * `:artifact_fields` - what each wrapping artifact contributes, in order: `:artifact` (the
      artifact itself), `:artifact_as_is` (the artifact itself without inheriting), a key, or a
      key path (list);
    * `:rules` - the ordered entry rules turning a value into a report (see `rule/0`), the last
      matching `:report` rule is also the final filter. Alternatively `:entries`, a
      `(path, value -> [entry])` function for a family whose values need custom handling;
    * `:review` - the review declaration (see `review/0`), default none;
    * `:build_order` - `:artifacts_first` (default) or `:direct_first`: which review source is
      evaluated first, which decides the error raised when both fail on malformed input;
    * `:inherit` - a trust-boundary policy replacing `Profile.inherit` for the reports found in
      wrapping artifacts (not for review containers);
    * `:also` - more sources (maps with the same `:direct`, `:artifact_fields`, `:entries` or
      `:rules`, `:inherit` and `:scope_copies` keys) collected after the declaration's own, before
      the review containers;
    * `:scope_copies` - `:keep` (default) or `{:drop, scopes}`: drop the entries of those scopes
      that equal the container's entry of the same key.

  `planner_entries/4` implements the second access pattern, a container searched under one
  prefix (see its documentation).
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Profile

  @type entry :: {path :: String.t(), report :: map()}

  @typedoc """
  An entry rule, tried in order against each encoded map value.

    * `{:report, predicate}` - the value itself when `predicate` accepts it (see
      `report_predicate/1`);
    * `{:summary, spec}` - a summary (`%{count: field, model: m, contract: c}`: `count` is
      numeric and `model` or `schema_contract` matches) kept as a report with its provenance
      fields `source_summary_schema_contract`, `source_summary_model` and
      `source_artifact_type` set;
    * `{:as_summary, predicate}` / `{:as_summary, predicate, prepare}` - a value accepted by
      `predicate` is a summary kept as a report (`prepare` first maps it, default identity), with
      the same provenance fields as `:summary`;
    * `{:fun, (map -> map | nil)}` - a function building the report or declining.
  """
  @type rule ::
          {:report, term()}
          | {:summary, %{count: String.t(), model: String.t(), contract: String.t()}}
          | {:as_summary, term()}
          | {:as_summary, term(), (map() -> map())}
          | {:fun, (map() -> map() | nil)}

  @typedoc """
  The rebuilding of reports from review rows:

    * `:type` and `:action` - what the profile's row matchers compare a row against;
    * `:rows_key` - names the rebuilt report's source (`<kind>.rows.<rows_key>`);
    * `:embedded` - the row keys whose map is the family row a review row embeds;
    * `:defaults` - `{key, [row key | {:fun, (row -> value)}]}`: the first truthy value (else the last)
      fills a missing key;
    * `:row` - a function from the rebuilt row to the row, or `nil` to drop it;
    * `:report` - the report built from the rows: `fields` (constant fields), `source`, the rows
      under `rows: {rows key, count key}` (default `{"rows", "row_count"}`, `nil` for none), one
      frequency map per `counts` entry (`{field, row key}` counts tokens, `{field, row key,
      :values}` the values as they are, `{field, row key, fun}` the values `fun` maps) and
      `extra: (rows, source -> map)` for the fields that need code; then the container's
      provenance and trust boundary.
  """
  @type review :: map()

  ## A whole family

  @doc "A family's reports as `{path, report}` entries, in collection order (see the module doc)."
  @spec reports(Profile.t(), map(), map()) :: [entry()]
  def reports(%Profile{} = profile, container, declaration) do
    sources = [declaration | Map.get(declaration, :also, [])]

    sources
    |> Enum.flat_map(&source_entries(profile, container, &1))
    |> Kernel.++(
      review_entries(
        profile,
        container,
        Map.get(declaration, :review),
        Map.get(declaration, :build_order, :artifacts_first)
      )
    )
    |> keep(final_predicate(declaration))
  end

  # The direct entries of a source, then those of its wrapping artifacts.
  defp source_entries(profile, container, source) do
    profile = with_inherit(profile, source)
    entries = entries_fun(source)

    direct_entries(
      container,
      profile,
      direct_paths(profile, Map.get(source, :direct, [])),
      entries,
      Map.get(source, :scope_copies, :keep)
    ) ++ artifact_entries(profile, container, Map.get(source, :artifact_fields, []), entries)
  end

  @doc "The entries whose report passes `predicate`, encoded."
  @spec keep([entry()], (map() -> as_boolean(term()))) :: [entry()]
  def keep(entries, predicate) do
    entries
    |> Enum.filter(fn {_path, report} -> predicate.(report) end)
    |> Enum.map(fn {path, report} -> {path, Encoding.encode_value(report)} end)
  end

  defp with_inherit(profile, %{inherit: inherit}), do: %{profile | inherit: inherit}
  defp with_inherit(profile, _declaration), do: profile

  defp entries_fun(%{entries: entries}) when is_function(entries, 2), do: entries

  defp entries_fun(%{rules: rules}) do
    fn path, value -> entries(path, value, &rule_entry(rules, &1, &2)) end
  end

  defp final_predicate(%{report?: predicate}), do: report_predicate(predicate)

  defp final_predicate(%{rules: rules}) do
    predicates = for {:report, predicate} <- rules, do: report_predicate(predicate)
    fn report -> Enum.any?(predicates, & &1.(report)) end
  end

  ## Direct paths

  @doc "Each key below each scope of the profile, then the container: `scope.key`, ..., `key`."
  @spec direct_paths(Profile.t(), [String.t()] | {:paths, [String.t()]}) :: [String.t()]
  def direct_paths(_profile, {:paths, paths}), do: paths

  def direct_paths(%Profile{} = profile, {:groups, groups}),
    do: Enum.flat_map(groups, &direct_paths(profile, &1))

  def direct_paths(%Profile{scopes: scopes}, keys) do
    for prefix <- Enum.map(scopes, &(&1 <> ".")) ++ [""], key <- keys, do: prefix <> key
  end

  @doc "`{path, value}` for each dotted path: `get_in/2` below a top-level key, `Map.get/2` for one."
  @spec direct_sources(map(), [String.t()]) :: [{String.t(), term()}]
  def direct_sources(container, paths) do
    Enum.map(paths, fn path ->
      case String.split(path, ".") do
        [key] -> {path, Map.get(container, key)}
        keys -> {path, nested(container, keys)}
      end
    end)
  end

  defp nested(%{} = map, [key | rest]), do: nested(Map.get(map, key), rest)
  defp nested(value, []), do: value
  defp nested(_value, _keys), do: nil

  @doc """
  The entries of the values at `paths`; with `{:drop, scopes}`, entries of those scopes equal to
  the container's entry of the same key are dropped first.
  """
  @spec direct_entries(
          map(),
          Profile.t(),
          [String.t()],
          (String.t(), term() -> [entry()]),
          term()
        ) ::
          [entry()]
  def direct_entries(container, %Profile{}, paths, entries, scope_copies \\ :keep) do
    container
    |> direct_sources(paths)
    |> drop_scope_copies(scope_copies)
    |> Enum.flat_map(fn {path, value} -> entries.(path, value) end)
  end

  defp drop_scope_copies(sources, :keep), do: sources

  defp drop_scope_copies(sources, {:drop, scopes}) do
    prefixes = Enum.map(scopes, &(&1 <> "."))

    root =
      sources
      |> Enum.reject(fn {path, _value} -> Enum.any?(prefixes, &String.starts_with?(path, &1)) end)
      |> Map.new(fn {path, value} -> {path, Encoding.encode_value(value)} end)

    Enum.reject(sources, fn {path, value} ->
      with %{} <- value,
           prefix when is_binary(prefix) <- Enum.find(prefixes, &String.starts_with?(path, &1)) do
        Map.get(root, String.replace_prefix(path, prefix, "")) == Encoding.encode_value(value)
      else
        _ -> false
      end
    end)
  end

  ## Entries

  @doc """
  Entries of a map or a (nested) list of maps, list elements at `[index]` paths:
  `builder.(path, map)` returns an entry, a list of entries or `nil`.
  """
  @spec entries(String.t(), term(), (String.t(), map() -> term())) :: [entry()]
  def entries(path, values, builder) when is_list(values) do
    values
    |> Enum.with_index()
    |> Enum.flat_map(fn {value, index} -> entries("#{path}[#{index}]", value, builder) end)
  end

  def entries(path, %{} = value, builder), do: map_entries(path, value, builder)
  def entries(_path, _value, _builder), do: []

  @doc "Like `entries/3` for a single map: lists are not expanded."
  @spec map_entries(String.t(), term(), (String.t(), map() -> term())) :: [entry()]
  def map_entries(path, %{} = value, builder), do: path |> builder.(value) |> built_entries()
  def map_entries(_path, _value, _builder), do: []

  defp built_entries({_path, %{}} = entry), do: [entry]
  defp built_entries(entries) when is_list(entries), do: Enum.filter(entries, &entry?/1)
  defp built_entries(_entry), do: []

  defp entry?({_path, %{}}), do: true
  defp entry?(_entry), do: false

  ## Entry rules

  defp rule_entry(rules, path, value) do
    report = Encoding.encode_value(value)

    Enum.find_value(rules, fn rule ->
      case apply_rule(rule, report) do
        nil -> nil
        built -> {path, built}
      end
    end)
  end

  defp apply_rule({:report, predicate}, report) do
    if report_predicate(predicate).(report), do: report
  end

  defp apply_rule({:summary, spec}, report) do
    if summary?(report, spec), do: summary_source(report, report)
  end

  defp apply_rule({:as_summary, predicate}, report),
    do: apply_rule({:as_summary, predicate, & &1}, report)

  defp apply_rule({:as_summary, predicate, prepare}, report) do
    if report_predicate(predicate).(report), do: report |> prepare.() |> summary_source(report)
  end

  defp apply_rule({:fun, fun}, report), do: fun.(report)

  defp summary_source(built, summary) do
    built
    |> Map.put("source_summary_schema_contract", Map.get(summary, "schema_contract"))
    |> Map.put("source_summary_model", Map.get(summary, "model"))
    |> Map.put("source_artifact_type", Map.get(summary, "source_artifact_type"))
  end

  # A summary counts something (stations, routes, ...) and names its model or contract.
  defp summary?(summary, %{count: count_field, model: model, contract: contract}) do
    count = Map.get(summary, count_field)

    (is_integer(count) or is_float(count)) and
      (Map.get(summary, "model") == model or Map.get(summary, "schema_contract") == contract)
  end

  @doc """
  A report predicate from a declaration. A predicate is a function, or a list of alternatives
  (any may hold), each one of:

    * `{:rows, contracts}` - the report has a `"rows"` list and its `schema_contract` is one of
      `contracts` (`nil` allowed);
    * `{:list, fields}` - one of the fields is a list;
    * `{:contract, contracts}` - the `schema_contract` is one of `contracts`;
    * `{:present, fields}` - one of the fields is neither `nil` nor `""`;
    * `{:keys, fields}` - one of the fields is a key of the report;
    * `{:field_in, field, values}` - the field is one of `values`;
    * `{:all, [alternative]}` - every alternative holds (any alternative may itself be a list);
    * a function.
  """
  @spec report_predicate(term()) :: (term() -> boolean())
  def report_predicate(predicate) when is_function(predicate, 1), do: predicate
  def report_predicate(predicate) when is_tuple(predicate), do: report_predicate([predicate])

  def report_predicate(predicates) when is_list(predicates) do
    fn
      %{} = report -> Enum.any?(predicates, &alternative?(&1, report))
      _other -> false
    end
  end

  defp alternative?({:rows, contracts}, report),
    do: is_list(Map.get(report, "rows")) and Map.get(report, "schema_contract") in contracts

  defp alternative?({:list, fields}, report), do: Enum.any?(fields, &is_list(Map.get(report, &1)))

  defp alternative?({:contract, contracts}, report),
    do: Map.get(report, "schema_contract") in contracts

  defp alternative?({:present, fields}, report),
    do: Enum.any?(fields, &(Map.get(report, &1) not in [nil, ""]))

  defp alternative?({:keys, fields}, report), do: Enum.any?(fields, &Map.has_key?(report, &1))
  defp alternative?({:field_in, field, values}, report), do: Map.get(report, field) in values

  defp alternative?({:all, alternatives}, report),
    do: Enum.all?(alternatives, &alternative?(&1, report))

  defp alternative?(alternatives, report) when is_list(alternatives),
    do: Enum.any?(alternatives, &alternative?(&1, report))

  defp alternative?(fun, report) when is_function(fun, 1), do: fun.(report)

  ## Wrapping artifacts

  @doc "The container's wrapping artifacts as `{path, artifact}` entries (artifacts encoded)."
  @spec artifacts(Profile.t(), map()) :: [entry()]
  def artifacts(%Profile{} = profile, container) do
    direct_entries(
      container,
      profile,
      direct_paths(profile, profile.artifact_keys),
      fn path, artifacts ->
        entries(path, artifacts, fn entry_path, artifact ->
          {entry_path, Encoding.encode_value(artifact)}
        end)
      end
    )
  end

  @doc """
  Entries of what each wrapping artifact contributes, in `fields` order: `:artifact`,
  `:artifact_as_is` (the artifact itself, not inheriting), a field or a field path. Every value
  but `:artifact_as_is` inherits the artifact's trust boundary through `Profile.inherit`.
  """
  @spec artifact_entries(Profile.t(), map(), list(), (String.t(), term() -> [entry()])) :: [
          entry()
        ]
  def artifact_entries(%Profile{} = profile, container, fields, entries) do
    profile
    |> artifacts(container)
    |> Enum.flat_map(fn {path, artifact} ->
      fields
      |> Enum.map(&artifact_source(path, artifact, &1))
      |> Enum.flat_map(fn
        {entry_path, value, :as_is} -> entries.(entry_path, value)
        {entry_path, value, :inherit} -> entries.(entry_path, profile.inherit.(value, artifact))
      end)
    end)
  end

  defp artifact_source(path, artifact, :artifact), do: {path, artifact, :inherit}
  defp artifact_source(path, artifact, :artifact_as_is), do: {path, artifact, :as_is}

  defp artifact_source(path, artifact, [_ | _] = field_path),
    do: {"#{path}.#{Enum.join(field_path, ".")}", get_in(artifact, field_path), :inherit}

  defp artifact_source(path, artifact, field),
    do: {"#{path}.#{field}", Map.get(artifact, field), :inherit}

  ## Review containers

  @doc """
  Entries `review.(kind, path, container)` builds from each review container kind of the
  profile, found directly (`source_<kind>` and `<kind>`) and in wrapping artifacts (the artifact
  itself and its `<kind>` field). `review` is a declaration (see `t:review/0`) or a function.
  """
  @spec review_entries(Profile.t(), map(), review() | function() | nil, atom()) :: [entry()]
  def review_entries(_profile, _container, nil, _build_order), do: []

  def review_entries(%Profile{} = profile, container, review, build_order) do
    builder = review_builder(review)

    Enum.flat_map(profile.container_kinds, fn {kind, matcher} ->
      entries = fn path, value -> entries(path, value, &builder.(kind, matcher, &1, &2)) end

      direct = fn ->
        direct_entries(
          container,
          profile,
          direct_paths(profile, ["source_" <> kind, kind]),
          entries
        )
      end

      artifacts = fn -> artifact_entries(profile, container, [:artifact, kind], entries) end

      case build_order do
        :direct_first ->
          direct_entries = direct.()
          direct_entries ++ artifacts.()

        :artifacts_first ->
          artifact_entries = artifacts.()
          direct.() ++ artifact_entries
      end
    end)
  end

  defp review_builder(builder) when is_function(builder, 4), do: builder

  defp review_builder(%{} = review) do
    fn kind, matcher, path, container -> review_report(kind, matcher, path, container, review) end
  end

  @doc """
  The report a review container rebuilds from the rows `matcher.(row, review)` accepts (see
  `t:review/0`); `nil` without rows.
  """
  @spec review_report(String.t(), function(), String.t(), map(), review()) :: entry() | nil
  def review_report(kind, matcher, path, container, %{} = review) do
    container = Encoding.encode_value(container)

    case review_rows(container, matcher, review) do
      [] ->
        nil

      rows ->
        {"#{path}.rows.#{review.rows_key}",
         review_report_fields(review, "#{kind}.rows.#{review.rows_key}", rows, container)}
    end
  end

  @doc "The rows of a review container matching the declaration, encoded as they are."
  @spec matching_rows(map(), function(), review()) :: [map()]
  def matching_rows(container, matcher, review) do
    container
    |> Map.get("rows", [])
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.filter(&matcher.(&1, review))
  end

  @doc "The rows of a review container matching the declaration, rebuilt (nils dropped)."
  @spec review_rows(map(), function(), review()) :: [map()]
  def review_rows(container, matcher, review) do
    container
    |> matching_rows(matcher, review)
    |> Enum.map(&review_row(&1, review))
    |> Enum.reject(&is_nil/1)
  end

  @doc """
  The whole reports review rows embed under `key`, in row order: a row's `source_review_row`
  one before the row's own.
  """
  @spec embedded_reports([map()], String.t()) :: [map()]
  def embedded_reports(rows, key) do
    Enum.flat_map(rows, fn row ->
      cond do
        is_map(get_in(row, ["source_review_row", key])) ->
          [get_in(row, ["source_review_row", key])]

        is_map(row[key]) ->
          [row[key]]

        true ->
          []
      end
    end)
  end

  @doc "The report with the review container's provenance and trust boundary, `nil`s dropped."
  @spec with_provenance(map(), map()) :: map()
  def with_provenance(report, container) do
    report
    |> maybe_put("provenance", Map.get(container, "provenance"))
    |> maybe_put("trust_boundary", Profile.trust_boundary(container))
    |> Encoding.compact_map()
  end

  @doc """
  A review row with the family row it embeds merged in (`:embedded`, first map found on the row
  or its `source_review_row`) and the `:defaults` filled (`{key, sources}`: the first truthy value, as `||`, of
  the row's keys, or of `{:fun, (row -> value)}`), `nil`s dropped. A `:row` function then keeps
  or drops (`nil`) or changes the row.
  """
  @spec review_row(map(), review()) :: map()
  def review_row(%{} = row, review) do
    embedded = row |> embedded_row(Map.get(review, :embedded, [])) |> Encoding.encode_value()

    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded)
    |> then(fn merged ->
      Enum.reduce(Map.get(review, :defaults, []), merged, fn {key, sources}, acc ->
        Map.put_new(acc, key, Enum.reduce(sources, nil, &(&2 || default_source(row, &1))))
      end)
    end)
    |> Encoding.compact_map()
    |> then(fn built ->
      case Map.get(review, :row) do
        nil -> built
        fun -> fun.(built)
      end
    end)
  end

  defp default_source(row, {:fun, fun}), do: fun.(row)
  defp default_source(row, key), do: row[key]

  defp embedded_row(_row, []), do: %{}

  defp embedded_row(row, [key | keys]) do
    cond do
      is_map(row[key]) -> row[key]
      is_map(get_in(row, ["source_review_row", key])) -> get_in(row, ["source_review_row", key])
      true -> embedded_row(row, keys)
    end
  end

  defp review_report_fields(review, source, rows, container) do
    spec = Map.merge(%{counts: [], rows: {"rows", "row_count"}}, review.report)

    spec.fields
    |> Map.put("source", source)
    |> Map.merge(rows_fields(spec.rows, rows))
    |> Map.merge(Map.new(spec.counts, &count_field(&1, rows)))
    |> Map.merge(extra_fields(spec, rows, source))
    |> with_provenance(container)
  end

  defp rows_fields(nil, _rows), do: %{}

  defp rows_fields({rows_key, count_key}, rows),
    do: %{rows_key => rows, count_key => length(rows)}

  defp count_field({field, row_key}, rows), do: count_field({field, row_key, :tokens}, rows)

  defp count_field({field, row_key, how}, rows) do
    values = Enum.map(rows, &Map.get(&1, row_key))

    {field,
     case how do
       :tokens -> Orbital.Lineage.Aggregate.token_frequencies(values)
       :values -> Orbital.Lineage.Aggregate.frequencies(values)
       normalize -> values |> Enum.map(normalize) |> Orbital.Lineage.Aggregate.frequencies()
     end}
  end

  defp extra_fields(%{extra: extra}, rows, source), do: extra.(rows, source)
  defp extra_fields(_spec, _rows, _source), do: %{}

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  ## Planner-style collection

  @doc """
  Reports found in one container under one path prefix, as `{path, report}` entries. Options:

    * `:direct` - keys looked up in the container (default `[]`), lists expanded at `[index]`
      paths;
    * `:lists` - `false` to take single maps only (default `true`);
    * `:embedded` - keys looked up in each wrapping artifact (see `Profile.artifact_keys`; the
      container itself counts as an artifact when it has `Profile.artifact_contract`), each
      report inheriting the artifact's trust boundary;
    * `:order` - `:artifact_major` (default) or `:key_major` for the embedded lookups;
    * `:self` - `{contract, :inherit | :as_is}`: an artifact whose `schema_contract` is
      `contract` is itself the report (inheriting its own trust boundary with `:inherit`)
      instead of being searched for `:embedded` keys;
    * `:suffix` - appended to the path of every report;
    * `:list_paths` - `:indexed` (default) or `:flat`: whether the reports of a list share the
      list's path instead of getting `[index]` paths;
    * `:keep` - a predicate; the reports failing it are dropped (before `:transform`);
    * `:transform` - a function applied to every report;
    * `:inherit` - a trust-boundary policy replacing `Profile.inherit`.

  The container is encoded first; `nil` is an empty container.
  """
  @spec planner_entries(Profile.t(), map() | nil, String.t(), keyword()) :: [entry()]
  def planner_entries(%Profile{} = profile, container, prefix, opts) do
    container = Encoding.encode_value(container || %{})
    profile = with_inherit(profile, Map.new(Keyword.take(opts, [:inherit])))
    suffix = Keyword.get(opts, :suffix, "")
    transform = Keyword.get(opts, :transform, & &1)
    keep = Keyword.get(opts, :keep, fn _report -> true end)
    entries = list_entries(Keyword.get(opts, :list_paths, :indexed))

    (direct(
       container,
       prefix,
       Keyword.get(opts, :direct, []),
       Keyword.get(opts, :lists, true),
       suffix,
       entries
     ) ++
       embedded(
         profile,
         container,
         prefix,
         Keyword.get(opts, :embedded, []),
         Keyword.get(opts, :order, :artifact_major),
         Keyword.get(opts, :self),
         suffix,
         entries
       ))
    |> Enum.filter(fn {_path, report} -> keep.(report) end)
    |> Enum.map(fn {path, report} -> {path, transform.(report)} end)
  end

  defp list_entries(:indexed), do: &entries/3
  defp list_entries(:flat), do: &flat_entries/3

  # The maps of a (nested) list, all at the list's own path.
  defp flat_entries(path, values, builder) when is_list(values),
    do: Enum.flat_map(values, &flat_entries(path, &1, builder))

  defp flat_entries(path, %{} = value, builder), do: map_entries(path, value, builder)
  defp flat_entries(_path, _value, _builder), do: []

  defp direct(container, prefix, keys, lists?, suffix, entries) do
    Enum.flat_map(keys, fn key ->
      path = "#{prefix}.#{key}#{suffix}"

      case {lists?, Map.get(container, key)} do
        {true, value} -> entries.(path, value, fn p, v -> {p, Encoding.encode_value(v)} end)
        {false, %{} = report} -> [{path, Encoding.encode_value(report)}]
        {false, _other} -> []
      end
    end)
  end

  defp embedded(_profile, _container, _prefix, [], _order, _self, _suffix, _entries), do: []

  defp embedded(profile, container, prefix, keys, :key_major, self, suffix, entries),
    do:
      Enum.flat_map(
        keys,
        &embedded(profile, container, prefix, [&1], :artifact_major, self, suffix, entries)
      )

  defp embedded(profile, container, prefix, keys, :artifact_major, self, suffix, entries) do
    profile
    |> planner_artifacts(container, prefix)
    |> Enum.flat_map(fn {path, artifact} ->
      case self do
        {contract, how} when is_map_key(artifact, "schema_contract") ->
          if artifact["schema_contract"] == contract,
            do: [{path, self_report(profile, artifact, how)}],
            else: embedded_in(profile, artifact, path, keys, suffix, entries)

        _ ->
          embedded_in(profile, artifact, path, keys, suffix, entries)
      end
    end)
  end

  defp self_report(profile, artifact, :inherit), do: profile.inherit.(artifact, artifact)
  defp self_report(_profile, artifact, :as_is), do: artifact

  defp embedded_in(profile, artifact, path, keys, suffix, entries) do
    Enum.flat_map(keys, fn key ->
      entries.("#{path}.#{key}#{suffix}", Map.get(artifact, key), fn entry_path, report ->
        {entry_path, profile.inherit.(Encoding.encode_value(report), artifact)}
      end)
    end)
  end

  @doc """
  The wrapping artifacts of a container as `{path, artifact}`: the maps (or lists of maps) under
  `Profile.artifact_keys`, then the container itself when it has `Profile.artifact_contract`.
  `container` must be encoded.
  """
  @spec planner_artifacts(Profile.t(), map(), String.t()) :: [entry()]
  def planner_artifacts(%Profile{} = profile, container, prefix) do
    self_artifact =
      if profile.artifact_contract &&
           Map.get(container, "schema_contract") == profile.artifact_contract,
         do: container

    (Enum.map(profile.artifact_keys, &{Map.get(container, &1), "#{prefix}.#{&1}"}) ++
       [{self_artifact, prefix}])
    |> Enum.flat_map(fn {artifacts, path} -> artifact_maps(artifacts, path) end)
  end

  defp artifact_maps(artifacts, path) when is_list(artifacts) do
    artifacts
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {%{} = artifact, index} -> [{"#{path}[#{index}]", Encoding.encode_value(artifact)}]
      {_other, _index} -> []
    end)
  end

  defp artifact_maps(%{} = artifact, path), do: [{path, Encoding.encode_value(artifact)}]
  defp artifact_maps(_artifacts, _path), do: []
end
