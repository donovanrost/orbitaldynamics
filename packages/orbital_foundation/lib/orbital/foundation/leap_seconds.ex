defmodule Orbital.Foundation.LeapSeconds.Handle do
  @moduledoc "A verified positive-step UTC publication. Construct with LeapSeconds.pin/3."
  @enforce_keys [:entries, :dataset, :bytes, :format, :relation, :expires_on, :expiry]
  defstruct @enforce_keys
end

defmodule Orbital.Foundation.LeapSeconds do
  @moduledoc """
  IERS TAI − UTC offsets for calendar UTC seconds since J2000 noon.

  Before 1972 UTC used rate adjustments outside this table. From the expiry
  date onward the last published offset is extrapolated for planning.
  """

  @external_resource Path.expand("../../../priv/Leap_Second.dat", __DIR__)
  @bytes File.read!(@external_resource)
  @sha256 "6cb6f5d4b819f2e568e25db4b0b26d89dedf031fdffb18bc94d40f4e94e268d7"
  unless Base.encode16(:crypto.hash(:sha256, @bytes), case: :lower) == @sha256 do
    raise "IERS leap-second file differs from the pinned digest"
  end

  alias Orbital.Foundation.LeapSecondTable
  {:ok, table} = LeapSecondTable.parse(@bytes, :leap_second_dat)
  @rows table.rows
  @start elem(hd(@rows), 0)
  unless Enum.all?(Enum.chunk_every(@rows, 2, 1, :discard), fn [{_, a}, {_, b}] -> b == a + 1 end),
         do: raise("compiled UTC conversion requires positive leap steps")

  @bulletin table.bulletin
  @expires_on table.expires_on
  @expiry Date.diff(@expires_on, ~D[2000-01-01]) * 86_400 - 43_200
  @retrieved_on ~D[2026-12-08]
  @source "https://hpiers.obspm.fr/iers/bul/bulc/Leap_Second.dat"
  @dataset Orbital.Artifact.Dataset.new!(%{
             "kind" => "iers.leap_seconds",
             "sha256" => @sha256,
             "byte_count" => byte_size(@bytes),
             "source" => @source,
             "version" => "Bulletin C #{@bulletin}",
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
    format: :leap_second_dat,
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
         true <-
           Enum.all?(Enum.chunk_every(t.rows, 2, 1, :discard), fn [{_, a}, {_, b}] ->
             b == a + 1
           end),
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
      false -> {:error, :negative_leap_second_unsupported}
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

  defp compare([], [{_, d} = row | _], _) when d != unquote(elem(List.last(@rows), 1) + 1),
    do: conflict(nil, row)

  defp compare([], [row | _], expiry) do
    if midnight(expiry) >= @expiry, do: {:extends_history, expiry}, else: conflict(nil, row)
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
      starts_at_utc_s: @start,
      last_entry: {u, d},
      relation: h.relation
    }
  end

  def tai_minus_utc(s, nil), do: tai_minus_utc(s)
  def tai_minus_utc(s, %Handle{entries: rows}), do: offset(s, rows)
  defp offset(s, [{u, _, d} | _]) when s >= u, do: d
  defp offset(s, [_ | rest]), do: offset(s, rest)
  defp offset(_, []), do: {:error, :utc_before_table}

  def utc_from_tai(s, %Handle{entries: rows}), do: inverse(s, rows)
  defp inverse(s, [{_, t, d} | _]) when s >= t, do: s - d

  defp inverse(s, [{_, t, _}, _ | _]) when s >= t - 1,
    do: {:error, :unrepresentable_utc_leap_second}

  defp inverse(s, [_ | rest]), do: inverse(s, rest)
  defp inverse(_, []), do: {:error, :utc_before_table}

  def provenance do
    %{
      source: @source,
      retrieved_on: @retrieved_on,
      bulletin_c: @bulletin,
      expires_on: @expires_on,
      sha256: @sha256,
      starts_at_utc_s: @start,
      expires_at_utc_s: @expiry,
      last_entry: unquote(List.last(@rows))
    }
  end

  def beyond_table?(utc) when is_number(utc), do: utc >= @expiry

  @doc "TAI − UTC in seconds, or an error before the first table entry."
  for {boundary, offset} <- Enum.reverse(@rows) do
    def tai_minus_utc(utc) when is_number(utc) and utc >= unquote(boundary), do: unquote(offset)
  end

  def tai_minus_utc(utc) when is_number(utc), do: {:error, :utc_before_table}

  @doc false
  for {boundary, offset} <- Enum.reverse(@rows) do
    def utc_from_tai(tai) when is_number(tai) and tai >= unquote(boundary + offset),
      do: tai - unquote(offset)

    if boundary != @start do
      def utc_from_tai(tai) when is_number(tai) and tai >= unquote(boundary + offset - 1),
        do: {:error, :unrepresentable_utc_leap_second}
    end
  end

  def utc_from_tai(tai) when is_number(tai), do: {:error, :utc_before_table}
end
