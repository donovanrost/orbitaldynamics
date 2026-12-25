defmodule Orbital.Astro.ReferenceData do
  @moduledoc "Ingest caller-supplied reference data and report its published coverage and quality."
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Astro.EarthOrientation.Series
  alias Orbital.Astro.InputIntegrity
  alias Orbital.Astro.ReferenceData.{Ingested, SpaceWeather}
  alias Orbital.Foundation.LeapSecondTable
  @dir Path.expand("../../../priv/reference_data", __DIR__)
  @external_resource Path.join(@dir, "SHA256SUMS")
  @pins (for line <- String.split(File.read!(@external_resource), "\n", trim: true), into: %{} do
           [digest, file] = String.split(line)
           path = Path.join(@dir, file)
           @external_resource path
           unless Encoding.sha256_hex(File.read!(path)) == digest,
             do: raise("invalid reference snapshot #{file}")

           {file, digest}
         end)

  def bundled(:earth_orientation), do: bundled_file(:finals2000a, "finals2000A.daily")

  def bundled(:leap_seconds) do
    h = Orbital.Foundation.LeapSeconds.table()

    ingest(h.format, h.bytes,
      source: h.dataset.source,
      retrieved_on: Orbital.Foundation.LeapSeconds.provenance().retrieved_on
    )
  end

  def bundled(_), do: {:error, :not_bundled}

  defp bundled_file(format, file) do
    path = Application.app_dir(:orbital_astro, "priv/reference_data/" <> file)

    ingest_file(format, path, %{"sha256" => Map.fetch!(@pins, file)},
      source: "Bundled " <> file,
      retrieved_on: ~D[2026-12-09]
    )
  end

  @doc "Verify an ingested leap publication against an independently supplied SHA-256."
  def pin_leap_seconds(%Ingested{publication: {format, bytes, opts}} = input, expected) do
    with {:ok, h} <- Orbital.Foundation.LeapSeconds.pin(bytes, format, expected),
         {:ok, ^input} <- ingest(format, bytes, opts) do
      {:ok, %{h | dataset: input.dataset}}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_leap_publication}
    end
  end

  def pin_leap_seconds(_, _), do: {:error, :invalid_leap_publication}

  def ingest(format, bytes, opts) when is_binary(bytes) do
    build(format, bytes, Encoding.sha256_hex(bytes), opts)
  end

  def ingest(_, _, _), do: {:error, :invalid_reference_bytes}

  def ingest_file(format, path, identity, opts) do
    consumer =
      if format in [:finals2000a, :finals1980, :eop_c04],
        do: "earth_orientation",
        else: "reference_data"

    with {:ok, %{bytes: bytes, evidence: e}} <-
           InputIntegrity.verify_file(path, identity, consumer: consumer),
         do: build(format, bytes, e["actual_sha256"], opts)
  end

  defp build(format, bytes, sha, opts) do
    with true <- Keyword.keyword?(opts),
         source when is_binary(source) <- opts[:source],
         true <- String.valid?(source) and String.trim(source) != "",
         true <- is_nil(opts[:retrieved_on]) or is_struct(opts[:retrieved_on], Date),
         true <- is_nil(opts[:retrieved_at]) or is_struct(opts[:retrieved_at], DateTime),
         utc = opts[:retrieved_at] && DateTime.shift_zone!(opts[:retrieved_at], "Etc/UTC"),
         date = (utc && DateTime.to_date(utc)) || opts[:retrieved_on],
         true <- is_nil(opts[:retrieved_on]) or opts[:retrieved_on] == date,
         opts = Keyword.merge(opts, retrieved_at: utc, retrieved_on: date),
         {:ok, kind, value, report} <- read(format, bytes, sha, opts),
         true <- is_map(report) and is_list(report["coverage"]) and is_map(report["segments"]) do
      metadata =
        Map.reject(
          %{
            "kind" => kind,
            "format" => Atom.to_string(format),
            "source" => source,
            "retrieved_at" => utc && DateTime.to_iso8601(utc),
            "retrieved_on" => date && Date.to_iso8601(date),
            "retrieval_basis" => if(date, do: "caller-reported")
          },
          fn {_, v} -> is_nil(v) end
        )

      report = Map.merge(report, metadata) |> Map.reject(fn {_, v} -> is_nil(v) end)

      fields = %{
        "kind" => kind,
        "source" => source,
        "sha256" => sha,
        "byte_count" => byte_size(bytes),
        "provenance" => Map.delete(report, "segments")
      }

      fields =
        if report["version"], do: Map.put(fields, "version", report["version"]), else: fields

      with {:ok, dataset} <- Dataset.from_map(fields) do
        value = if is_struct(value, Series), do: %{value | dataset: dataset}, else: value

        publication =
          if is_struct(value, LeapSecondTable),
            do: {format, bytes, [source: source, retrieved_on: date, retrieved_at: utc]}

        {:ok, %Ingested{dataset: dataset, value: value, report: report, publication: publication}}
      end
    else
      {:error, _} = e -> e
      _ -> {:error, :invalid_ingestion_options}
    end
  end

  defp read(format, bytes, sha, opts) when format in [:finals2000a, :finals1980, :eop_c04] do
    with {:ok, s} <- Series.parse_snapshot(bytes, Keyword.put(opts, :format, format), sha) do
      p = s.provenance
      [a, b] = s.dataset.provenance["file_span"] || [s.first_mjd, s.last_mjd]

      groups =
        Map.new(p.groups, fn {group, runs} ->
          {Atom.to_string(group),
           Enum.map(runs, fn r ->
             Map.put(
               span(
                 r.first_mjd,
                 r.last_mjd,
                 "closed",
                 "daily"
               ),
               "status",
               Atom.to_string(r.status)
             )
           end)}
        end)

      pole_columns = if format == :finals1980, do: ~w(dPsi dEps), else: ~w(dX dY)

      report = %{
        "file_coverage" => [span(a, b, "closed", "daily")],
        "coverage" => [span(s.first_mjd, s.last_mjd, "closed", "daily")],
        "segments" => groups,
        "column_set" => Atom.to_string(p.column_set),
        "subdaily" => s.dataset.provenance["subdaily"],
        "leap_table_sha256" => p.leap_table.sha256,
        "coverage_mjd" => p.coverage_mjd,
        "units" => %{
          "x,y" => "arcsec",
          "UT1-UTC" => "s",
          Enum.join(pole_columns, ",") => "mas",
          "LOD" => "ms converted to s"
        },
        "columns" =>
          ~w(x y UT1-UTC) ++
            pole_columns ++ if(p.column_set == :bulletin_b, do: [], else: ["LOD"])
      }

      report =
        if format == :eop_c04,
          do:
            Map.merge(report, %{
              "version" => "EOP 20 C04, IAU 2000, 0h UTC",
              "columns" => ~w(x y UT1-UTC dX dY LOD),
              "unused_columns" => ~w(xrt yrt),
              "celestial_pole_placeholder_end_mjd_exclusive" =>
                Orbital.Astro.EarthOrientation.C04.pole_offsets_start_mjd(),
              "units" => %{
                "x,y" => "arcsec",
                "UT1-UTC,LOD" => "s",
                "dX,dY" => "arcsec converted to mas",
                "xrt,yrt" => "arcsec/day"
              },
              "formal_errors" =>
                "published one-sigma values at source nodes in original column units"
            }),
          else: report

      {:ok, s.dataset.kind, s, report}
    end
  end

  defp read(format, bytes, _, _) when format in [:leap_second_dat, :leap_seconds_list] do
    with {:ok, t} <- LeapSecondTable.parse(bytes, format) do
      coverage = span(41317, Date.diff(t.expires_on, ~D[1858-11-17]), "half_open", "step")

      report = %{
        "coverage" => [coverage],
        "segments" => %{"tai_minus_utc" => [Map.put(coverage, "status", "published")]},
        "expires_on" => Date.to_iso8601(t.expires_on),
        "updated_at" => t.updated_at && DateTime.to_iso8601(t.updated_at),
        "version" =>
          if(t.bulletin, do: "Bulletin C #{t.bulletin}", else: DateTime.to_iso8601(t.updated_at)),
        "units" => %{"tai_minus_utc" => "s"}
      }

      {:ok, "iers.leap_seconds", t, report}
    end
  end

  defp read(:celestrak_sw_csv, bytes, _, opts) do
    with {:ok, t, report} <- SpaceWeather.parse(bytes, opts),
         do: {:ok, "celestrak.space_weather", t, report}
  end

  defp read(module, bytes, _, opts) when is_atom(module) do
    if Code.ensure_loaded?(module) and function_exported?(module, :kind, 0) and
         function_exported?(module, :parse, 2) do
      with {:ok, value, report} <- module.parse(bytes, opts),
           do: {:ok, module.kind(), value, report}
    else
      {:error, :unknown_reference_format}
    end
  end

  defp read(_, _, _, _), do: {:error, :unknown_reference_format}

  defp span(a, b, bounds, cadence),
    do: %{"first_mjd" => a, "last_mjd" => b, "bounds" => bounds, "cadence" => cadence}
end
