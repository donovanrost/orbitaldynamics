defmodule Orbital.OrbitData.Catalog do
  @moduledoc """
  Immutable, offline snapshot of namespaced space objects. Members are decoded in
  bytewise name order, with zero-based record indices within each member. SGP4
  mean elements and osculating Cartesian states remain distinct orbit forms.
  """
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Astro.ReferenceData.{Finding, Policy}
  alias Orbital.Foundation.Epoch
  alias Orbital.OrbitData.Catalog.{Identity, Reader, CovariancePolicy}
  @version "1"
  defstruct [:entries, :primary, :aliases, :dataset, :report, :lock]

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
      rows: [],
      primary: %{},
      alias_pairs: [],
      errors: [],
      warnings: [],
      duplicate: false,
      count: 0,
      sgp4_count: 0,
      supplied_count: 0,
      min: nil,
      max: nil
    }

    {details, acc} =
      Enum.map_reduce(members, init, fn {name, bytes, d}, acc ->
        {acc, details} = Reader.reduce(name, bytes, d, acc, &collect/2)

        {{name, Map.put(details, "declaration", declarations[name])}, acc}
      end)

    details = Map.new(details)
    rows = acc.rows |> Enum.reverse() |> List.to_tuple()
    # Construct the immutable multimap in bulk. Most identifiers have one
    # match; only shared aliases need the grouping pass.
    aliases = :maps.from_list(acc.alias_pairs)

    aliases =
      if map_size(aliases) == length(acc.alias_pairs),
        do: aliases,
        else:
          Enum.reduce(acc.alias_pairs, %{}, fn {id, [i]}, map ->
            Map.update(map, id, [i], &[i | &1])
          end)

    collisions =
      for {id, [_, _ | _] = indices} <- aliases,
          do: %{
            "alias" => Identity.json(id),
            "primaries" => Enum.map(indices, &Identity.json(elem(rows, &1).id))
          }

    collisions = Enum.sort_by(collisions, & &1["alias"])

    report = %{
      "contract_version" => @version,
      "members" => Enum.map(dataset.members, &Map.merge(&1, details[&1["name"]])),
      "counts" => %{
        "sgp4" => acc.sgp4_count,
        "state" => acc.count - acc.sgp4_count,
        "supplied" => acc.supplied_count,
        "absent" => acc.count - acc.supplied_count
      },
      "accepted" => acc.count,
      "errors" => Enum.reverse(acc.errors),
      "warnings" => Enum.reverse(acc.warnings),
      "error_count" => length(acc.errors),
      "excluded_count" => if(mode == :exclude, do: length(acc.errors), else: 0),
      "on_record_error" => to_string(mode),
      "epoch_range_tai_s" => if(acc.count > 0, do: [acc.min, acc.max], else: :null),
      "alias_collisions" => collisions
    }

    if acc.duplicate or (mode == :fail and acc.errors != []) do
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
         entries: rows,
         primary: acc.primary,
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
    if Map.has_key?(a.primary, e.id) do
      error = %{
        "level" => "record",
        "member" => e.member,
        "record" => e.record,
        "reason" => "duplicate_primary",
        "id" => Identity.json(e.id)
      }

      %{a | duplicate: true, errors: [error | a.errors]}
    else
      pairs = Enum.reduce(e.aliases, a.alias_pairs, fn id, pairs -> [{id, [a.count]} | pairs] end)

      %{
        a
        | rows: [e | a.rows],
          primary: Map.put(a.primary, e.id, a.count),
          alias_pairs: pairs,
          count: a.count + 1,
          min: min(a.min || Epoch.to_seconds(e.tai_epoch), Epoch.to_seconds(e.tai_epoch)),
          max: max(a.max || Epoch.to_seconds(e.tai_epoch), Epoch.to_seconds(e.tai_epoch)),
          sgp4_count: if(elem(e.orbit, 0) == :sgp4, do: a.sgp4_count + 1, else: a.sgp4_count),
          supplied_count:
            if(e.covariance == :absent, do: a.supplied_count, else: a.supplied_count + 1)
      }
    end
  end

  def fetch(snapshot, id) do
    with {:ok, index} <- Map.fetch(snapshot.primary, id), do: {:ok, elem(snapshot.entries, index)}
  end

  def by_alias(snapshot, id),
    do: Enum.map(Map.get(snapshot.aliases, id, []), &elem(snapshot.entries, &1))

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
      limit = get_in(settings, ["catalog", "element_age"])

      init = %{
        count: 0,
        min_days: nil,
        max_days: nil,
        over_limit: 0,
        outcome: :pass,
        exceedances: []
      }

      result =
        Enum.reduce(0..(tuple_size(snapshot.entries) - 1)//1, init, fn i, acc ->
          e = elem(snapshot.entries, i)
          lo = Epoch.diff(start, e.tai_epoch) / 86400
          hi = Epoch.diff(stop, e.tai_epoch) / 86400

          acc = %{
            acc
            | count: i + 1,
              min_days: min(acc.min_days || lo, lo),
              max_days: max(acc.max_days || hi, hi)
          }

          case Finding.limit_outcome(max(abs(lo), abs(hi)), limit) do
            :pass ->
              acc

            outcome ->
              %{
                acc
                | outcome: outcome,
                  over_limit: acc.over_limit + 1,
                  exceedances: [
                    %{id: Identity.json(e.id), min_days: lo, max_days: hi} | acc.exceedances
                  ]
              }
          end
        end)

      {:ok, %{result | exceedances: Enum.reverse(result.exceedances)}}
    else
      false -> {:error, :reversed_span}
      error -> error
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

  def covariance(entry, %CovariancePolicy{} = policy, query) do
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
  defp recovered_axis_km(%{eccentricity: e, inclination_deg: i, mean_motion_rev_per_day: n})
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

  defp recovered_axis_km(_), do: {:unsupported, :no_independent_age_calibration}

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
