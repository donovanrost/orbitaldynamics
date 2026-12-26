defmodule Orbital.OrbitData.Catalog do
  @moduledoc """
  Immutable, offline snapshot of namespaced space objects. Members are decoded in
  bytewise name order, with zero-based record indices within each member. SGP4
  mean elements and osculating Cartesian states remain distinct orbit forms.

  Use `fetch/2`, `entry/2` and enumeration for complete typed entries. Each
  access reconstructs a row. For bulk work, `assess/3` scans the TAI column,
  `ids/1` reads primary identifiers and `elements/1` shares the packed block
  with the SGP4 batch kernel.
  """
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Astro.ReferenceData.{Finding, Policy}
  alias Orbital.Foundation.Epoch
  alias Orbital.OrbitData.Catalog.{Identity, Reader, CovariancePolicy, Store, Elements, Index}
  alias Orbital.OrbitData.Ephemeris
  @version "1"
  defstruct [
    :store,
    :count,
    :epoch_range,
    :age_ranges,
    :primary,
    :aliases,
    :dataset,
    :report,
    :lock
  ]

  @doc "Stream TLE sets to a collectable in snapshot order. See Tle.encode/2 for field policies."
  def write_tle(%__MODULE__{} = snapshot, target, opts \\ []) do
    {policy, opts} = Keyword.pop(opts, :on_row_error, :halt)
    config = Orbital.OrbitData.Tle.Writer.options(opts)

    write_rows(
      snapshot,
      target,
      policy,
      {"", ""},
      &Orbital.OrbitData.Tle.Writer.row(&1, &2, &3, config)
    )
  end

  @doc "Stream a KVN sequence or XML NDM collection with a shared caller-owned header."
  def write_omm(%__MODULE__{} = snapshot, target, opts \\ []) do
    {policy, opts} = Keyword.pop(opts, :on_row_error, :halt)

    with {:ok, {_, _, _, wrapper} = config} <-
           Orbital.OrbitData.OmmElements.prepare(opts, false, true) do
      write_rows(
        snapshot,
        target,
        policy,
        wrapper,
        &Orbital.OrbitData.OmmElements.row(&1, &2, &3, config)
      )
    end
  end

  defp write_rows(%{store: store, count: n}, target, policy, wrapper, encode) do
    Orbital.OrbitData.ElementBatch.write(
      0..(n - 1)//1,
      target,
      policy,
      &Store.write_row(store, &1, encode),
      &Store.id(store, &1),
      wrapper
    )
  end

  @doc "Build from {relative_name, bytes, declaration} members and caller-reported provenance."
  def ingest(members, opts) when is_list(members) and members != [] and is_list(opts) do
    with true <- Keyword.keyword?(opts) and Enum.uniq(Keyword.keys(opts)) == Keyword.keys(opts),
         {:ok, opts} <-
           Keyword.validate(opts, [:source, :retrieved_at, :version, on_record_error: :fail]),
         true <- is_nil(opts[:retrieved_at]) or is_struct(opts[:retrieved_at], DateTime),
         mode when mode in [:exclude, :fail] <- opts[:on_record_error],
         {:ok, members} <- prepare(members),
         declarations = Map.new(members, fn {n, _, d} -> {n, Reader.json(d)} end),
         declaration_digest = Encoding.content_digest(declarations),
         {:ok, dataset} <- dataset(members, declaration_digest, opts) do
      build(members, declarations, declaration_digest, dataset, mode)
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_catalog_options}
    end
  end

  def ingest(_, _), do: {:error, :invalid_members}

  defp prepare(members) do
    Enum.reduce_while(members, {:ok, []}, fn
      {n, b, d}, {:ok, acc} when is_binary(n) and is_binary(b) ->
        with true <- String.valid?(n), {:ok, d} <- Reader.declaration(d) do
          {:cont, {:ok, [{n, b, d} | acc]}}
        else
          false -> {:halt, {:error, :invalid_member_name}}
          {:error, r} -> {:halt, {:error, {r, n}}}
        end

      _, _ ->
        {:halt, {:error, :invalid_member}}
    end)
    |> case do
      {:ok, list} -> {:ok, Enum.sort_by(list, &elem(&1, 0))}
      error -> error
    end
  end

  defp dataset(members, declaration_digest, opts) do
    fields = %{
      "kind" => "space_object_catalog",
      "source" => opts[:source],
      "provenance" =>
        Map.reject(
          %{
            "retrieved_at" => opts[:retrieved_at] && DateTime.to_iso8601(opts[:retrieved_at]),
            "declarations_sha256" => declaration_digest,
            "declarations_location" => "report.members[].declaration"
          },
          fn {_, v} -> is_nil(v) end
        )
    }

    fields =
      if Keyword.has_key?(opts, :version),
        do: Map.put(fields, "version", opts[:version]),
        else: fields

    {:ok, Dataset.collection!(fields, Enum.map(members, fn {n, b, _} -> {n, b} end))}
  rescue
    ArgumentError -> {:error, :invalid_dataset}
  end

  defp build(members, declarations, declaration_digest, dataset, mode) do
    init = %{
      store: Store.new(members),
      member: 0,
      primary: [],
      alias_pairs: [],
      errors: [],
      warnings: [],
      count: 0,
      sgp4_count: 0,
      supplied_count: 0,
      min: nil,
      max: nil
    }

    {details, acc} =
      Enum.map_reduce(members, init, fn {name, bytes, d}, acc ->
        {acc, details} = Reader.reduce(name, bytes, d, acc, &collect/2)

        {{name, Map.put(details, "declaration", declarations[name])},
         %{acc | member: acc.member + 1}}
      end)

    details = Map.new(details)
    store = acc.store
    {primary, duplicates} = Index.build(acc.primary, &Store.id(store, &1))
    {aliases, shared} = Index.build(acc.alias_pairs, &Store.alias_id(store, &1))

    duplicate_errors =
      duplicates
      |> Enum.sort_by(fn {_, [first | _]} -> first end)
      |> Enum.map(fn {id, rows} ->
        %{
          "level" => "record",
          "reason" => "duplicate_primary",
          "id" => Identity.json(id),
          "occurrences" => Enum.map(rows, &Store.location(store, &1))
        }
      end)

    errors = Enum.reverse(acc.errors, duplicate_errors)

    collisions =
      for {id, indices} <- shared,
          do: %{
            "alias" => Identity.json(id),
            "primaries" => Enum.map(indices, &Identity.json(Store.id(store, &1)))
          }

    collisions = Enum.sort_by(collisions, & &1["alias"])

    n_oem = map_size(store.ephemerides)

    report = %{
      "contract_version" => @version,
      "members" => Enum.map(dataset.members, &Map.merge(&1, details[&1["name"]])),
      "counts" => %{
        "sgp4" => acc.sgp4_count,
        "state" => acc.count - acc.sgp4_count - n_oem,
        "supplied" => acc.supplied_count,
        "absent" => acc.count - acc.supplied_count
      },
      "accepted" => acc.count,
      "errors" => errors,
      "warnings" => Enum.reverse(acc.warnings),
      "error_count" => length(errors),
      "excluded_count" => if(mode == :exclude, do: length(acc.errors), else: 0),
      "on_record_error" => to_string(mode),
      "epoch_range_tai_s" =>
        if(acc.count > 0, do: [Epoch.to_seconds(acc.min), Epoch.to_seconds(acc.max)], else: :null),
      "alias_collisions" => collisions
    }

    report = if n_oem == 0, do: report, else: put_in(report, ["counts", "ephemeris"], n_oem)

    if duplicates != [] or (mode == :fail and acc.errors != []) do
      {:error, {:invalid_snapshot, report}}
    else
      selection = %{
        "contract_version" => @version,
        "declarations_sha256" => declaration_digest,
        "report_sha256" => Encoding.content_digest(report),
        "on_record_error" => to_string(mode)
      }

      lock = %{
        "role" => "space_object_catalog",
        "ref" => Dataset.ref(dataset),
        "selection" => selection,
        "dataset" => Dataset.to_map(dataset)
      }

      {:ok,
       %__MODULE__{
         store: store,
         count: acc.count,
         epoch_range: {acc.min, acc.max},
         age_ranges: if(n_oem > 0, do: age_ranges(store)),
         primary: primary,
         aliases: aliases,
         dataset: dataset,
         report: report,
         lock: lock
       }}
    end
  end

  defp collect({:ok, entry, notes}, acc),
    do: collect({:ok, entry}, %{acc | warnings: Enum.reverse(notes, acc.warnings)})

  defp collect({:error, e}, a), do: %{a | errors: [e | a.errors]}

  defp collect({:ok, e}, a) do
    pairs =
      Enum.reduce(e.aliases, a.alias_pairs, fn id, pairs -> [Index.key(id, a.count) | pairs] end)

    tai = e.tai_epoch

    %{
      a
      | store: Store.append(a.store, e, a.member, a.count),
        primary: [Index.key(e.id, a.count) | a.primary],
        alias_pairs: pairs,
        count: a.count + 1,
        min: if(a.min == nil or Epoch.compare(tai, a.min) == :lt, do: tai, else: a.min),
        max: if(a.max == nil or Epoch.compare(tai, a.max) == :gt, do: tai, else: a.max),
        sgp4_count: if(elem(e.orbit, 0) == :sgp4, do: a.sgp4_count + 1, else: a.sgp4_count),
        supplied_count:
          if(e.covariance == :absent, do: a.supplied_count, else: a.supplied_count + 1)
    }
  end

  @doc "Number of accepted rows."
  def size(%__MODULE__{count: count}), do: count

  @doc "Materialize one entry by zero-based row in snapshot order."
  def entry(%__MODULE__{count: n, store: store}, row)
      when is_integer(row) and row >= 0 and row < n, do: Store.entry(store, row)

  def entry(%__MODULE__{}, _), do: raise(ArgumentError, "row outside snapshot")

  @doc "Packed block for native batch propagation, including placeholders for state rows."
  def elements(%__MODULE__{store: store}),
    do: %Elements{data: store.data, ephemerides: store.ephemerides}

  @doc "Primary identifiers in snapshot order."
  def ids(%__MODULE__{store: store, count: n}),
    do: for(i <- 0..(n - 1)//1, do: Store.id(store, i))

  @doc "Find a zero-based row by primary identifier without materializing the entry."
  def row(snapshot, id) do
    case Index.lookup(snapshot.primary, id, &Store.id(snapshot.store, &1)) do
      [i] -> {:ok, i}
      [] -> :error
    end
  end

  def fetch(snapshot, id) do
    with {:ok, index} <- row(snapshot, id), do: {:ok, entry(snapshot, index)}
  end

  def by_alias(snapshot, id),
    do:
      Enum.map(
        Index.lookup(snapshot.aliases, id, &Store.alias_id(snapshot.store, &1)),
        &entry(snapshot, &1)
      )

  @doc "Rebuild and check exact bytes, interpretation and report against a recorded lock entry."
  def replay(members, opts, expected) when is_map(expected) do
    with {:ok, s} <- ingest(members, opts) do
      if Map.take(s.lock, ~w(role ref selection)) == Map.take(expected, ~w(role ref selection)),
        do: {:ok, s},
        else: {:error, :catalog_lock_mismatch}
    end
  end

  def replay(_, _, _), do: {:error, :invalid_catalog_lock}

  def age_days(entry, ref) do
    with {:ok, tai} <- Epoch.convert(ref, :tai),
         do: {:ok, Epoch.diff(tai, entry.tai_epoch) / 86400}
  end

  def assess(snapshot, %Epoch{} = ref, policy), do: assess(snapshot, {ref, ref}, policy)

  def assess(snapshot, {a, b}, %Policy{settings: settings}) do
    with {:ok, start} <- Epoch.convert(a, :tai),
         {:ok, stop} <- Epoch.convert(b, :tai),
         true <- Epoch.compare(start, stop) != :gt do
      if map_size(snapshot.store.ephemerides) > 0 do
        mixed_assessment(snapshot, start, stop, settings)
      else
        limit = get_in(settings, ["catalog", "element_age"])

        {minimum, maximum, outcome} = bounds(snapshot.epoch_range, start, stop, limit)
        rows = if outcome == :pass, do: [], else: exceedances(snapshot.store, start, stop, limit)

        {:ok,
         %{
           count: snapshot.count,
           min_days: minimum,
           max_days: maximum,
           outcome: outcome,
           over_limit: length(rows),
           exceedances: rows
         }}
      end
    else
      false -> {:error, :reversed_span}
      error -> error
    end
  end

  # Only mixed snapshots need separate corners. Compute them once, so
  # passing assessments touch just the sparse coverage descriptors.
  defp age_ranges(store) do
    {_, ranges} =
      for <<s::signed-64, fs::64 <- store.tai>>, reduce: {0, %{}} do
        {i, ranges} ->
          k = if Map.has_key?(store.ephemerides, i), do: :ephemeris_age, else: :element_age
          t = Epoch.new!(s, fs, :tai)

          {i + 1,
           Map.update(ranges, k, {t, t}, fn {a, b} ->
             {if(Epoch.compare(t, a) == :lt, do: t, else: a),
              if(Epoch.compare(t, b) == :gt, do: t, else: b)}
           end)}
      end

    ranges
  end

  defp mixed_assessment(snapshot, a, b, settings) do
    store = snapshot.store

    limits = %{
      element_age: get_in(settings, ["catalog", "element_age"]),
      ephemeris_age: get_in(settings, ["catalog", "ephemeris_age"])
    }

    checks =
      Map.new(snapshot.age_ranges, fn {kind, range} ->
        {kind, bounds(range, a, b, limits[kind])}
      end)

    gaps = for {i, e} <- store.ephemerides, not Ephemeris.covers?(e, a, b), do: i
    age_outcomes = Enum.map(checks, fn {_, {_, _, outcome}} -> outcome end)

    bad =
      if Enum.all?(age_outcomes, &(&1 == :pass)),
        do: [],
        else: exceedances(store, a, b, {:mixed, limits})

    outcome =
      cond do
        gaps != [] or :fail in age_outcomes -> :fail
        :warn in age_outcomes -> :warn
        true -> :pass
      end

    {lo, hi, _} = bounds(snapshot.epoch_range, a, b, nil)

    {:ok,
     %{
       count: snapshot.count,
       min_days: lo,
       max_days: hi,
       age_ranges_days: Map.new(checks, fn {k, {l, h, _}} -> {k, {l, h}} end),
       outcome: outcome,
       over_limit: length(bad),
       exceedances: bad,
       coverage_gaps: Enum.map(Enum.sort(gaps), &Identity.json(Store.id(store, &1)))
     }}
  end

  defp bounds({nil, nil}, _, _, _), do: {nil, nil, :pass}

  # Signed age decreases monotonically with element epoch. The largest
  # absolute age over every row and query time is therefore attained at
  # one of these two corners. A single policy threshold governs all rows.
  defp bounds({earliest, latest}, start, stop, limit) do
    lo = Epoch.diff(start, latest) / 86400
    hi = Epoch.diff(stop, earliest) / 86400
    {lo, hi, Finding.limit_outcome(max(abs(lo), abs(hi)), limit)}
  end

  defp exceedances(store, start, stop, limit) do
    {_, rows} =
      for <<s::signed-64, fs::64 <- store.tai>>, reduce: {0, []} do
        {i, rows} ->
          tai = %Epoch{scale: :tai, seconds: s, femtoseconds: fs}
          lo = Epoch.diff(start, tai) / 86400
          hi = Epoch.diff(stop, tai) / 86400

          {kind, threshold} =
            case limit do
              {:mixed, limits} ->
                k = if Map.has_key?(store.ephemerides, i), do: :ephemeris_age, else: :element_age
                {k, limits[k]}

              _ ->
                {nil, limit}
            end

          case Finding.limit_outcome(max(abs(lo), abs(hi)), threshold) do
            :pass ->
              {i + 1, rows}

            outcome ->
              row = %{id: Identity.json(Store.id(store, i)), min_days: lo, max_days: hi}
              row = if kind, do: Map.merge(row, %{kind: kind, outcome: outcome}), else: row
              {i + 1, [row | rows]}
          end
      end

    Enum.reverse(rows)
  end

  def covariance(%{orbit: {:ephemeris, e}} = entry, %CovariancePolicy{} = p, query) do
    case Ephemeris.covariance(e, query, p.max_offset_s) do
      :absent when not is_nil(p.rules) -> {:unsupported, :not_gp_elements}
      :absent when is_nil(p.matrix_km2) -> {:unavailable, :no_covariance}
      :absent -> constant(entry, p, query)
      result -> result
    end
  end

  def covariance(%{covariance: {:supplied, _} = supplied}, %CovariancePolicy{}, _), do: supplied

  def covariance(%{orbit: {:sgp4, gp}} = entry, %CovariancePolicy{rules: rules}, query)
      when not is_nil(rules) do
    e = gp.eccentricity

    with {:ok, age} <- age_days(entry, query),
         {:ok, a} <- recovered_axis_km(gp),
         {:ok, evidence} <-
           Orbital.Astro.AssumedCovariance.evaluate(
             rules,
             a * (1 - e) - 6378.135,
             a * (1 + e) - 6378.135,
             e,
             gp.inclination_deg,
             age
           ) do
      {:assumed,
       Map.merge(evidence, %{
         frame: :rtn_of_object_at_query_epoch,
         query_epoch: query,
         element_epoch: gp.epoch,
         mean_element_convention: :sgp4_wgs72_brouwer,
         perigee_altitude_km: a * (1 - e) - 6378.135,
         apogee_altitude_km: a * (1 + e) - 6378.135,
         age_s: age * 86400,
         propagated: false
       })}
    end
  end

  def covariance(%{orbit: {:state, _}}, %CovariancePolicy{rules: rules}, _)
      when not is_nil(rules),
      do: {:unsupported, :not_gp_elements}

  def covariance(%{covariance: :absent}, %CovariancePolicy{matrix_km2: nil}, _),
    do: {:unavailable, :no_covariance}

  def covariance(entry, %CovariancePolicy{} = policy, query), do: constant(entry, policy, query)

  defp constant(entry, policy, query) do
    with {:ok, age} <- age_days(entry, query) do
      {:assumed,
       %{
         matrix_km2: policy.matrix_km2,
         frame: :rtn_of_object_at_query_epoch,
         query_epoch: query,
         element_age_days: age,
         model_id: policy.declaration["model_id"],
         model_digest: policy.digest,
         model: :constant_with_element_age,
         propagated: false
       }}
    end
  end

  # Vallado SGP4 initl: recover the Brouwer mean motion before classifying the apsides.
  @doc "Brouwer mean semimajor axis in km recovered from WGS-72 GP elements."
  def recovered_axis_km(%{eccentricity: e, inclination_deg: i, mean_motion_rev_per_day: n})
      when e >= 0 and e < 1 and n > 0 do
    radius = 6378.135
    motion = n * (2 * :math.pi() / 86400)
    ak = (398_600.8 / (motion * motion)) ** (1 / 3) / radius
    cos_i = :math.cos(i * :math.pi() / 180)
    d1 = 0.75 * 0.001082616 * (3 * cos_i * cos_i - 1) / (1 - e * e) ** 1.5
    delta = d1 / (ak * ak)
    corrected = ak * (1 - delta * delta - delta * (1 / 3 + 134 * delta * delta / 81))
    {:ok, radius * ak * (1 + d1 / (corrected * corrected)) ** (2 / 3)}
  rescue
    ArithmeticError -> {:unsupported, :no_independent_age_calibration}
  end

  def recovered_axis_km(_), do: {:unsupported, :no_independent_age_calibration}

  @doc "Load the digest-pinned, synthetic offline example."
  def bundled do
    root = Application.app_dir(:orbital_orbit_data, "priv/catalog")

    decls = [
      {"alpha.tle", %{format: :tle, namespace: "SATCAT"}},
      {"mean.omm", %{format: :omm, namespace: "SATCAT"}},
      {"state.opm", %{format: :opm, primary: {"EXAMPLE", "00017"}}}
    ]

    members = for {name, d} <- decls, do: {name, File.read!(Path.join(root, name)), d}

    manifest =
      Enum.map_join(members, fn {name, b, _} -> Encoding.sha256_hex(b) <> "  " <> name <> "\n" end)

    if manifest == File.read!(Path.join(root, "SHA256SUMS")),
      do: ingest(members, source: "synthetic offline example"),
      else: {:error, :bundled_checksum_mismatch}
  end
end

defimpl Enumerable, for: Orbital.OrbitData.Catalog do
  alias Orbital.OrbitData.Catalog
  def count(s), do: {:ok, s.count}
  def member?(_, _), do: {:error, __MODULE__}

  def slice(s),
    do:
      {:ok, s.count,
       fn start, len, step ->
         Enum.map(0..(len - 1)//1, &Catalog.entry(s, start + &1 * step))
       end}

  def reduce(s, acc, fun),
    do: Enumerable.reduce(0..(s.count - 1)//1, acc, fn i, a -> fun.(Catalog.entry(s, i), a) end)
end
