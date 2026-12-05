defmodule Orbital.Lineage.Summary do
  @moduledoc """
  The summary stage: one summary of all the reports a family collected.

  `build/2` takes the collected sources (`[{path, report}]`) and a declaration:

      %{
        prepare: fn report -> report end,            # optional per-report normalisation
        header: %{
          contract: {:constant, "x_report.v1"} | {:derived, "x_report.v1"},
          trust: %{row: [path], report: [path | {:list, path}]} | :report,
          counts: false,                             # optional: leave out the three token counts
          source_contracts: [{field, contract}]      # optional
        },
        steps: [step]
      }

  The summary starts with the header (see `header/3`), then every step is applied in order to
  the accumulated map of fields:

    * `{:fields, [{field, kind, reader}]}` - merged across reports by `kind`
      (`Orbital.Lineage.Aggregate`), the non-`nil` results added;
    * `{:put, field, fun}` - `field => fun.(reports)`;
    * `{:merge, fun}` - merges `fun.(fields)` into the fields;
    * `{:acc, fun}` - replaces the fields with `fun.(fields)`;
    * `{:routes, field, routes, opts}` - `field => %{name => route}` for every key named by any
      of the maps in the fields the `routes` read: `routes` is a list of
      `{route field, source field, default}` and a route is the map of those values for the key
      (`nil` ones dropped, a missing key giving the default); `nil` when no key is named. With
      `directions: field` the sorted names (blank ones left out) are put under `field`.

    * `{:subset, predicate, steps, opts}` - runs `steps` on the reports `predicate` selects only
      (a sub-summary) and lays the fields it produces over the accumulated ones; `drop: :empty`
      first drops the `nil`, `0`, `[]` and `%{}` values, so an empty sub-summary field never
      replaces a field of the whole;

  The result drops `nil` fields. `[]` sources give `nil`. `header: false` leaves out the header
  fields altogether.

  ### Parts

  A declaration `%{parts: [{predicate, declaration}], merge: declaration}` summarizes the sources
  of each part apart (the sources `predicate.(report)` selects, a part without any gives
  nothing) and then summarizes the part summaries, as `[{nil, summary}]` sources, with the
  `merge` declaration: for reports of two shapes that are summarized separately and then
  combined. `nil` without any source.

  Header fields: `"paths"`, `"contract"`, `"count"`, `"source_summary_model_counts"`,
  `"source_summary_schema_contract_counts"`, `"source_artifact_type_counts"`,
  `"trust_boundary_status"` (`"declared"` or `"missing"`), `"trust_boundaries"`, and one field
  per `:source_contracts` entry holding the contract when all the reports that name one agree
  on it. `trust: :report` reads only the report's own `trust_boundary`,
  `provenance.trust_boundary`, `metadata.trust_boundary` and `trust_boundaries` list; `{:report, entries}` adds report entries to those. `counts:
  false` leaves out the three `source_*_counts` fields.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Aggregate

  @type declaration :: map()

  @report_trust %{
    row: [],
    report: [
      ["trust_boundary"],
      ["provenance", "trust_boundary"],
      ["metadata", "trust_boundary"],
      {:list, ["trust_boundaries"]}
    ]
  }

  @doc "The summary of `sources` (`[{path, report}]`), or `nil` without sources."
  @spec build([{String.t(), map()}], declaration()) :: map() | nil
  def build([], _declaration), do: nil

  def build(sources, %{parts: parts, merge: merge}) do
    parts
    |> Enum.map(fn {predicate, declaration} ->
      sources |> Enum.filter(fn {_path, report} -> predicate.(report) end) |> build(declaration)
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&{nil, &1})
    |> build(merge)
  end

  def build(sources, declaration) do
    prepare = Map.get(declaration, :prepare, & &1)
    reports = Enum.map(sources, fn {_path, report} -> prepare.(report) end)

    declaration.steps
    |> Enum.reduce(header(sources, reports, declaration.header), &step(&1, &2, reports))
    |> Encoding.compact_map()
  end

  defp step({:fields, specs}, fields, reports),
    do: Map.merge(fields, Aggregate.fields(reports, specs))

  defp step({:put, field, fun}, fields, reports), do: Map.put(fields, field, fun.(reports))
  defp step({:merge, fun}, fields, _reports), do: Map.merge(fields, fun.(fields))
  defp step({:acc, fun}, fields, _reports), do: fun.(fields)

  defp step({:subset, predicate, steps, opts}, fields, reports) do
    subset = Enum.filter(reports, predicate)

    sub =
      steps
      |> Enum.reduce(%{}, &step(&1, &2, subset))
      |> Encoding.compact_map()

    sub =
      if opts[:drop] == :empty,
        do: Map.reject(sub, fn {_k, v} -> v in [0, [], %{}] end),
        else: sub

    Map.merge(fields, sub)
  end

  defp step({:routes, field, routes, opts}, fields, _reports) do
    sources =
      for {key, source, default} <- routes, do: {key, route_source(fields, source), default}

    names =
      sources
      |> Enum.flat_map(fn {_key, map, _default} -> Map.keys(map) end)
      |> Enum.map(&to_string/1)
      |> Enum.uniq()
      |> Enum.sort()

    routing =
      Map.new(names, fn name ->
        {name,
         sources
         |> Map.new(fn {key, map, default} -> {key, Map.get(map, name, default)} end)
         |> Encoding.compact_map()}
      end)

    fields
    |> Map.put(field, if(routing == %{}, do: nil, else: routing))
    |> then(fn fields ->
      case Keyword.fetch(opts, :directions) do
        {:ok, key} -> Map.put(fields, key, if(names == [], do: nil, else: names))
        :error -> fields
      end
    end)
  end

  defp route_source(fields, {:sorted, field}) do
    for {key, values} <- route_source(fields, field),
        sorted = Aggregate.strings([values]),
        sorted != nil,
        into: %{},
        do: {to_string(key), sorted}
  end

  defp route_source(fields, field), do: if(is_map(fields[field]), do: fields[field], else: %{})

  @doc "The header fields of a summary (see the module documentation)."
  @spec header([{String.t(), map()}], [map()], map()) :: map()
  def header(_sources, _reports, false), do: %{}

  def header(sources, reports, header) do
    trust_boundaries = trust_boundaries(reports, header.trust)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => contract(reports, header.contract),
      "count" => length(sources),
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries
    }
    |> Map.merge(source_counts(reports, header))
    |> Map.merge(
      Map.new(Map.get(header, :source_contracts, []), fn {field, contract} ->
        {field, agreed_contract(reports, contract)}
      end)
    )
  end

  defp source_counts(_reports, %{counts: false}), do: %{}

  defp source_counts(reports, _header) do
    %{
      "source_summary_model_counts" => token_counts(reports, "source_summary_model"),
      "source_summary_schema_contract_counts" =>
        token_counts(reports, "source_summary_schema_contract"),
      "source_artifact_type_counts" => token_counts(reports, "source_artifact_type")
    }
  end

  defp token_counts(reports, field),
    do: reports |> Enum.map(&Map.get(&1, field)) |> Aggregate.token_frequencies()

  defp contract(_reports, {:constant, contract}), do: contract

  # The contract the reports name (their `source_summary_schema_contract`, else their
  # `schema_contract`): the one, `nil` for none, the default for several.
  defp contract(reports, {:derived, default}) do
    reports
    |> Enum.map(
      &(Map.get(&1, "source_summary_schema_contract") || Map.get(&1, "schema_contract"))
    )
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      _contracts -> default
    end
  end

  defp agreed_contract(reports, expected) do
    reports
    |> Enum.map(&Map.get(&1, "source_summary_schema_contract"))
    |> Enum.filter(&(&1 == expected))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      _contracts -> nil
    end
  end

  @doc """
  The sorted, de-duplicated trust boundaries of the reports. `trust.row` paths are read from
  every row of a report that has rows (else from the report itself); `trust.report` paths from
  the report. A `{:list, path}` entry contributes every element of a list, a `{:fun, fun}` entry
  what `fun.(report)` returns (a value or a list).
  """
  @spec trust_boundaries(
          [map()],
          %{row: [term()], report: [term()]} | :report | {:report, [term()]}
        ) ::
          [term()]
  def trust_boundaries(reports, :report), do: trust_boundaries(reports, @report_trust)

  def trust_boundaries(reports, {:report, extra}),
    do: trust_boundaries(reports, %{@report_trust | report: @report_trust.report ++ extra})

  def trust_boundaries(reports, %{row: row_paths, report: report_paths}) do
    reports
    |> Enum.flat_map(fn report ->
      rows = if is_list(report["rows"]), do: report["rows"], else: [report]

      Enum.map(rows, &row_boundary(Encoding.encode_value(&1), row_paths)) ++
        report_boundaries(report, report_paths)
    end)
    |> normalize()
  end

  defp row_boundary(row, paths) do
    Enum.find_value(paths, fn
      key when is_binary(key) -> Map.get(row, key)
      path when is_list(path) -> get_in(row, path)
    end)
  end

  defp report_boundaries(report, paths) do
    Enum.flat_map(paths, fn
      {:list, path} -> List.wrap(get_in(report, path))
      {:fun, fun} -> List.wrap(fun.(report))
      path -> [get_in(report, path)]
    end)
  end

  @doc "Trust boundary values encoded, blanks dropped, de-duplicated and sorted."
  @spec normalize([term()]) :: [term()]
  def normalize(values) do
    values
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end
end
