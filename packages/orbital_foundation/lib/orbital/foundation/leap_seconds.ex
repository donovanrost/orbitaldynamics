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

  @rows (for line <- String.split(@bytes, "\n"),
             String.trim(line) != "",
             not String.starts_with?(line, "#") do
           [mjd, day, month, year, offset] = String.split(line)

           date =
             Date.new!(String.to_integer(year), String.to_integer(month), String.to_integer(day))

           unless String.to_float(mjd) == Date.diff(date, ~D[1858-11-17]),
             do: raise("invalid IERS MJD")

           {Date.diff(date, ~D[2000-01-01]) * 86_400 - 43_200, String.to_integer(offset)}
         end)

  @start Date.diff(~D[1972-01-01], ~D[2000-01-01]) * 86_400 - 43_200
  unless hd(@rows) == {@start, 10}, do: raise("invalid first IERS offset")

  for [{a, before}, {b, after_step}] <- Enum.chunk_every(@rows, 2, 1, :discard) do
    unless a < b and after_step == before + 1, do: raise("unsupported IERS leap-second step")
  end

  [bulletin] =
    Regex.run(~r/^#\s+Updated through IERS Bulletin (\d+) /m, @bytes, capture: :all_but_first)

  [day, month, year] =
    Regex.run(~r/^#\s+File expires on (\d+) (\w+) (\d{4})\s*$/m, @bytes, capture: :all_but_first)

  months =
    ~w(January February March April May June July August September October November December)

  month_number = months |> Enum.with_index(1) |> Map.new() |> Map.fetch!(month)
  @bulletin String.to_integer(bulletin)
  @expires_on Date.new!(String.to_integer(year), month_number, String.to_integer(day))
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
