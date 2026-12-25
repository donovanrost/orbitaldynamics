defmodule Orbital.Foundation.LeapSeconds.Handle do
  @moduledoc "A verified signed-step UTC publication. Construct with LeapSeconds.pin/3."
  @enforce_keys [:entries, :dataset, :bytes, :format, :relation, :expires_on, :expiry]
  defstruct @enforce_keys
end

defmodule Orbital.Foundation.LeapSeconds do
  @moduledoc """
  IERS TAI − UTC offsets for calendar UTC seconds since J2000 noon.

  Before 1972 the frozen USNO segments and 1960 extension apply. From the expiry
  date onward the last published offset is extrapolated for planning.
  """

  @external_resource Path.expand("../../../priv/leap-seconds.list", __DIR__)
  @bytes File.read!(@external_resource)
  @sha256 "db5a895f16853b03bfc865e8d68f9fc8710ef1740e3400c701cd46a5bbbc3433"
  unless Base.encode16(:crypto.hash(:sha256, @bytes), case: :lower) == @sha256 do
    raise "IERS leap-second file differs from the pinned digest"
  end

  alias Orbital.Foundation.{LeapSecondTable, UtcHistory}
  {:ok, table} = LeapSecondTable.parse(@bytes, :leap_seconds_list)
  @rows table.rows
  @start elem(hd(@rows), 0)
  unless List.starts_with?(@rows, UtcHistory.modern()), do: raise("UTC publications disagree")
  @version DateTime.to_iso8601(table.updated_at)
  @expires_on table.expires_on
  @expiry Date.diff(@expires_on, ~D[2000-01-01]) * 86_400 - 43_200
  @retrieved_on ~D[2026-12-09]
  @source "https://data.iana.org/time-zones/tzdb/leap-seconds.list"
  @dataset Orbital.Artifact.Dataset.new!(%{
             "kind" => "iers.leap_seconds",
             "sha256" => @sha256,
             "byte_count" => byte_size(@bytes),
             "source" => @source,
             "version" => @version,
             "provenance" => %{
               "retrieved_on" => Date.to_iso8601(@retrieved_on),
               "expires_on" => Date.to_iso8601(@expires_on),
               "starts_at_utc_s" => @start
             }
           })
  def dataset, do: @dataset

  alias __MODULE__.Handle

  @compiled %Handle{
    entries: for({u, d} <- Enum.reverse(@rows), do: {u, u + d, d}),
    dataset: @dataset,
    bytes: @bytes,
    format: :leap_seconds_list,
    relation: :identical,
    expires_on: @expires_on,
    expiry: @expiry
  }
  def table, do: @compiled

  def options(nil), do: []
  def options(%Handle{} = h), do: [leap_seconds: h]

  def dataset(nil), do: @dataset
  def dataset(%Handle{} = h), do: h.dataset
  def expiry(nil), do: @expiry
  def expiry(%Handle{} = h), do: h.expiry

  @doc "Verify exact publication bytes and resolve the UTC conversion table."
  def pin(bytes, format, expected)
      when is_binary(bytes) and format in [:leap_second_dat, :leap_seconds_list] do
    with ^expected <- Orbital.Artifact.Encoding.sha256_hex(bytes),
         {:ok, t} <- LeapSecondTable.parse(bytes, format),
         {:ok, relation} <- history(t) do
      dataset =
        Orbital.Artifact.Dataset.new!(%{
          "kind" => "iers.leap_seconds",
          "sha256" => expected,
          "byte_count" => byte_size(bytes),
          "source" => if(t.bulletin, do: "IERS Leap_Second.dat", else: "IANA leap-seconds.list"),
          "version" =>
            if(t.bulletin,
              do: "Bulletin C #{t.bulletin}",
              else: DateTime.to_iso8601(t.updated_at)
            ),
          "provenance" => %{
            "format" => Atom.to_string(format),
            "expires_on" => Date.to_iso8601(t.expires_on),
            "starts_at_utc_s" => @start
          }
        })

      {:ok,
       %Handle{
         entries: for({u, d} <- Enum.reverse(t.rows), do: {u, u + d, d}),
         dataset: dataset,
         bytes: bytes,
         format: format,
         relation: relation,
         expires_on: t.expires_on,
         expiry: midnight(t.expires_on)
       }}
    else
      {:error, _} = error -> error
      _ -> {:error, :source_digest_mismatch}
    end
  end

  def pin(_, _, _), do: {:error, :invalid_leap_table}

  @doc "Recheck serialized conversion data against the exact publication before reuse."
  def verify(%Handle{dataset: %Orbital.Artifact.Dataset{kind: "iers.leap_seconds"} = d} = h) do
    with {:ok, actual} <- pin(h.bytes, h.format, d.sha256),
         true <- d.byte_count == byte_size(h.bytes) and d.version == actual.dataset.version,
         true <- d.provenance["expires_on"] == Date.to_iso8601(actual.expires_on),
         true <- %{actual | dataset: d} == h do
      :ok
    else
      _ -> {:error, :invalid_leap_table}
    end
  end

  def verify(_), do: {:error, :invalid_leap_table}

  defp history(t) do
    case reconcile(t) do
      {:error, _} = err -> err
      relation -> {:ok, relation}
    end
  end

  defp midnight(date), do: Date.diff(date, ~D[2000-01-01]) * 86400 - 43200

  @doc "Compare the common history, including transitions inside the claimed coverage."
  def reconcile(%LeapSecondTable{rows: rows, expires_on: expiry}),
    do: compare(@rows, rows, expiry)

  defp compare([r | a], [r | b], expiry), do: compare(a, b, expiry)

  defp compare([], [], expiry) do
    case Date.compare(expiry, @expires_on) do
      :eq -> :identical
      :lt -> {:older_validity, expiry}
      :gt -> {:extends_validity, expiry}
    end
  end

  defp compare([{u, _} = row | _], [], expiry) do
    if midnight(expiry) <= u, do: {:older_validity, expiry}, else: conflict(row, nil)
  end

  defp compare([], [{utc, _} = row | _], expiry) do
    if utc >= @expiry, do: {:extends_history, expiry}, else: conflict(nil, row)
  end

  defp compare([a | _], [b | _], _), do: conflict(a, b)
  defp conflict(a, b), do: {:error, {:leap_second_table_conflict, {a, b}}}

  def provenance(nil), do: provenance()

  def provenance(%Handle{} = h) do
    [{u, _, d} | _] = h.entries

    %{
      source: h.dataset.source,
      sha256: h.dataset.sha256,
      expires_on: h.expires_on,
      expires_at_utc_s: h.expiry,
      history_sha256: UtcHistory.sha256(),
      history_starts_at_utc_s: UtcHistory.start(),
      starts_at_utc_s: @start,
      last_entry: {u, d},
      relation: h.relation
    }
  end

  def tai_minus_utc(s, nil), do: tai_minus_utc(s)
  def tai_minus_utc(s, %Handle{entries: [{u, _, d} | _]}) when s >= u, do: d
  def tai_minus_utc(s, %Handle{relation: :identical}), do: tai_minus_utc(s)
  def tai_minus_utc(s, %Handle{entries: rows}), do: offset(s, rows)
  defp offset(s, [{u, _, d} | _]) when s >= u, do: d

  defp offset(s, [{u, _, d}, {_, _, prev} | _]) when d < prev and s >= u - 1,
    do: {:error, :nonexistent_utc}

  defp offset(s, [_ | rest]), do: offset(s, rest)
  defp offset(s, []), do: UtcHistory.offset(s)

  def utc_from_tai(s, nil), do: utc_from_tai(s)
  def utc_from_tai(s, %Handle{relation: :identical}), do: utc_from_tai(s)
  def utc_from_tai(s, %Handle{entries: rows}), do: inverse(s, rows)
  defp inverse(s, [{_, t, d} | _]) when s >= t, do: s - d

  defp inverse(s, [{_, t, d}, {_, _, prev} | _]) when d > prev and s >= t - 1,
    do: {:error, :unrepresentable_utc_leap_second}

  defp inverse(s, [_ | rest]), do: inverse(s, rest)
  defp inverse(s, []), do: UtcHistory.count(s)

  def provenance do
    %{
      source: @source,
      retrieved_on: @retrieved_on,
      updated_at: @version,
      expires_on: @expires_on,
      sha256: @sha256,
      history_sha256: UtcHistory.sha256(),
      history_starts_at_utc_s: UtcHistory.start(),
      starts_at_utc_s: @start,
      expires_at_utc_s: @expiry,
      last_entry: unquote(List.last(@rows))
    }
  end

  def beyond_table?(utc) when is_number(utc), do: utc >= @expiry

  @doc "TAI − UTC in seconds, or an error before the first table entry."
  @steps Enum.zip(@rows, [nil | @rows]) |> Enum.reverse()
  for {{boundary, offset}, previous} <- @steps do
    def tai_minus_utc(utc) when is_number(utc) and utc >= unquote(boundary), do: unquote(offset)

    if previous && elem(previous, 1) > offset do
      def tai_minus_utc(utc) when is_number(utc) and utc >= unquote(boundary - 1),
        do: {:error, :nonexistent_utc}
    end
  end

  def tai_minus_utc(utc) when is_number(utc), do: UtcHistory.offset(utc)

  @doc false
  for {{boundary, offset}, previous} <- @steps do
    def utc_from_tai(tai) when is_number(tai) and tai >= unquote(boundary + offset),
      do: tai - unquote(offset)

    if previous && elem(previous, 1) < offset do
      def utc_from_tai(tai) when is_number(tai) and tai >= unquote(boundary + offset - 1),
        do: {:error, :unrepresentable_utc_leap_second}
    end
  end

  def utc_from_tai(tai) when is_number(tai), do: UtcHistory.count(tai)

  @doc false
  def modern_start, do: @start

  @doc false
  def to_tai_parts(s, fs, leap, _h) when s < @start or (s == @start and leap),
    do: UtcHistory.forward(s, fs, leap)

  def to_tai_parts(s, fs, false, h) do
    with d when is_integer(d) <- tai_minus_utc(s, h), do: {:ok, s + d, fs}
  end

  def to_tai_parts(s, fs, true, h) do
    with d when is_integer(d) <- tai_minus_utc(s, h),
         prev when prev == d - 1 <- tai_minus_utc(s - 1, h) do
      {:ok, s + prev, fs}
    else
      _ -> {:error, :invalid_leap_second}
    end
  end

  @doc false
  def from_tai_parts(s, fs, _) when s < @start + 10, do: UtcHistory.inverse(s, fs)

  def from_tai_parts(s, fs, h) do
    case utc_from_tai(s, h) do
      u when is_integer(u) -> {:ok, u, fs, false}
      {:error, :unrepresentable_utc_leap_second} -> {:ok, utc_from_tai(s + 1, h), fs, true}
    end
  end

  @doc "Whether a UTC count interval crosses a change of offset or rate."
  def transition?(lo, hi, h) do
    Enum.any?((h || @compiled).entries, fn {u, _, _} -> lo < u and u <= hi end) or
      (lo < @start and UtcHistory.segment(lo) != UtcHistory.segment(hi))
  end
end
