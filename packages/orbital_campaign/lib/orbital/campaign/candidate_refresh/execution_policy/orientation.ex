defmodule Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Orientation do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.{Coefficients, Series, Timeline}
  alias Orbital.Foundation.{Epoch, LeapSeconds}

  @keys ~w(leap_seconds bytes sha256 format subdaily column_set predicted retrieved_on as_of max_age_days)
  @formats %{
    {"finals2000a", "bulletin_a"} => {:finals2000a, :bulletin_a},
    {"finals2000a", "bulletin_b"} => {:finals2000a, :bulletin_b},
    {"eop_c04", "c04"} => {:eop_c04, :c04}
  }

  @records Orbital.Astro.Environment.GeometryValidationRecords.records()
           |> Enum.filter(
             &(&1["id"] in ~w(environment.earth_rotation.cio geometry.wgs84_station time.scales))
           )
  def records, do: @records

  # Catalog validation recaptures the policy before returning the artifact.
  # Share only the parser result, keyed by every parser input. Each capture
  # still checks the pin, age, interpolation support and derived document.
  @cache_key {__MODULE__, :source}
  def with_source_cache(fun) do
    previous = Process.put(@cache_key, :empty)

    try do
      fun.()
    after
      if is_nil(previous), do: Process.delete(@cache_key), else: Process.put(@cache_key, previous)
    end
  end

  defp parse(bytes, opts) do
    case Process.get(@cache_key) do
      {^bytes, ^opts, series} ->
        {:ok, series}

      :empty ->
        with {:ok, series} <- Series.parse(bytes, opts) do
          Process.put(@cache_key, {bytes, opts, series})
          {:ok, series}
        end

      _ ->
        Series.parse(bytes, opts)
    end
  end

  def capture(nil, _), do: {:error, :missing_source}

  def capture(%{"bytes" => bytes, "sha256" => pin} = input, coverage)
      when is_binary(bytes) and byte_size(bytes) <= 65_536 do
    first = Epoch.new!(coverage["starts_at_s"], :tdb)
    last = Epoch.new!(coverage["ends_at_s"], :tdb)
    eop = Map.put_new(input, "predicted", "reject")

    with [] <- Map.keys(input) -- @keys,
         true <- not Regex.match?(~r/[^\x20-\x7e\r\n\t]/, bytes),
         {format, columns} when is_atom(format) <-
           @formats[{input["format"], input["column_set"]}],
         predicted when is_atom(predicted) and not is_nil(predicted) <-
           %{"allow" => :allow, "reject" => :reject}[eop["predicted"]],
         {:ok, components} <- Orbital.Astro.EarthOrientation.Subdaily.from_map(input),
         {:ok, retrieved} <- date(input, "retrieved_on"),
         {:ok, age} <- age_options(input),
         {:ok, leaps} <- leap_pin(Map.fetch(input, "leap_seconds")),
         {:ok, series} <-
           parse(bytes,
             leap_seconds: leaps,
             format: format,
             subdaily: components,
             column_set: columns,
             retrieved_on: retrieved
           ),
         :ok <- verify_pin(series, pin),
         {:ok, timeline} <- Timeline.preflight(series, first, last, [predicted: predicted] ++ age),
         :ok <- check_support(timeline, first, last) do
      {:ok, %{input: eop, timeline: timeline, first: first, last: last}}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_eop_source}
    end
  end

  def capture(_, _), do: {:error, :invalid_eop_source}

  defp leap_pin(:error), do: {:ok, nil}

  defp leap_pin({:ok, %{"bytes" => bytes, "sha256" => sha, "format" => name} = input})
       when map_size(input) == 3 and is_binary(bytes) and byte_size(bytes) <= 65536 do
    with true <- String.valid?(bytes),
         {:ok, format} <-
           Map.fetch(
             %{"leap_second_dat" => :leap_second_dat, "leap_seconds_list" => :leap_seconds_list},
             name
           ) do
      LeapSeconds.pin(bytes, format, sha)
    else
      _ -> {:error, :invalid_leap_table}
    end
  end

  defp leap_pin(_), do: {:error, :invalid_leap_table}

  def describe(%{timeline: timeline}) do
    %{
      model: :iau_2006_2000a_cio,
      frame_bridge: :eme2000_frame_bias,
      cip_evaluation: :cip_table,
      cip_step_s: 14400,
      coefficients_sha256: Coefficients.dataset().sha256,
      eop_source:
        Map.merge(Timeline.describe(timeline), %{
          consumer: :earth_orientation,
          byte_count: timeline.source.dataset.byte_count
        })
    }
  end

  defp verify_pin(%{provenance: %{sha256: pin}}, pin), do: :ok
  defp verify_pin(_, _), do: {:error, :source_digest_mismatch}

  defp date(map, key) do
    case Map.fetch(map, key) do
      :error -> {:ok, nil}
      {:ok, value} when is_binary(value) -> Date.from_iso8601(value)
      _ -> {:error, :invalid_date}
    end
  end

  defp age_options(%{"as_of" => _, "max_age_days" => limit} = input) do
    with {:ok, as_of} <- date(input, "as_of"), do: {:ok, [as_of: as_of, max_age_days: limit]}
  end

  defp age_options(input) when is_map_key(input, "as_of") or is_map_key(input, "max_age_days"),
    do: {:error, :invalid_snapshot_age_policy}

  defp age_options(_), do: {:ok, []}

  # Cubic interpolation only uses outer nodes with the same quality as both
  # brackets. Mixed support falls back to linear. Derived LOD needs its UT1 slope.
  defp padded?(series, [first, last]),
    do: floor(first) > series.first_mjd and ceil(last) < series.last_mjd

  defp check_support(%{source: series, predicted: policy, span_evidence: span}, first, last) do
    with {:ok, a} <- Series.to_tai(series, first),
         {:ok, b} <- Series.to_tai(series, last),
         {:ok, utc} <- Epoch.convert(b, :utc, LeapSeconds.options(series.leap_seconds)),
         {:ok, support} <-
           Series.prediction_support(series, [{Epoch.to_seconds(a), Epoch.to_seconds(b)}]) do
      cond do
        Epoch.to_seconds(utc) >= LeapSeconds.expiry(series.leap_seconds) ->
          {:error, :expired_leap_table}

        not padded?(series, span.requested_utc_mjd) ->
          {:error, :missing_interpolation_support}

        policy == :reject and
            (Map.has_key?(span.bracket_node_status_counts.celestial_pole, :absent) or
               Enum.any?(support, fn {_, s} -> s.count > 0 end)) ->
          {:error, :observed_eop_required}

        true ->
          :ok
      end
    end
  end
end
