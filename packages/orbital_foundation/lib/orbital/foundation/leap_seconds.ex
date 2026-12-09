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

  @doc "Compare a caller-supplied table to the compiled UTC conversion baseline."
  def reconcile(%LeapSecondTable{rows: rows, expires_on: expiry}) do
    if rows == @rows do
      case Date.compare(expiry, @expires_on) do
        :eq -> :identical
        :gt -> {:extends_validity, expiry}
        :lt -> {:older_validity, expiry}
      end
    else
      n = Enum.zip(@rows, rows) |> Enum.take_while(fn {a, b} -> a == b end) |> length()
      {:error, {:leap_second_table_conflict, {Enum.at(@rows, n), Enum.at(rows, n)}}}
    end
  end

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
