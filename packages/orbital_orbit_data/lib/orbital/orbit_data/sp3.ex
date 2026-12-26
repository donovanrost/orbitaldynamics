defmodule Orbital.OrbitData.SP3 do
  @moduledoc """
  Position-only SP3-c/d precise ephemerides. Parses uncompressed bytes.

  Epochs are exact in the declared scale. Each epoch carries a map from satellite
  identifiers to position records in the file's terrestrial frame. An all-zero
  vector becomes nil. Clock values and optional EP correlations are discarded.
  Requires the header order at every epoch and a regular grid without leap labels.
  """
  alias Orbital.Foundation.Epoch

  @scales %{
    "GPS" => :gps,
    "UTC" => :utc,
    "TAI" => :tai,
    "GAL" => :galileo,
    "BDT" => :beidou,
    "GLO" => :glonass
  }
  @origin :calendar.datetime_to_gregorian_seconds({{2000, 1, 1}, {12, 0, 0}})

  def parse(<<"#", version, "P", _::binary>> = bytes) when version in [?c, ?d] do
    [first, "##" <> _ = second, plus | _] =
      lines = :binary.split(bytes, ["\r\n", "\n"], [:global, :trim])

    {header, body} = Enum.split_while(lines, &(not String.starts_with?(&1, "*")))

    system = header |> Enum.find(&String.starts_with?(&1, "%c")) |> binary_part(9, 3)

    scale = Map.fetch!(@scales, system)
    [_, _, _, interval | _] = String.split(second)
    step = ticks(interval)
    count = integer(binary_part(first, 32, 7))
    true = step > 0 and count > 0
    total = integer(binary_part(plus, 3, 3))

    sats =
      for "+ " <> rest <- header,
          <<id::binary-size(3) <- binary_part(rest, 7, byte_size(rest) - 7)>>,
          id not in ["  0", " 00"],
          id != "   ",
          do: id

    true = length(sats) == total and Enum.uniq(sats) == sats
    true = Enum.all?(sats, &Regex.match?(~r/^[A-Z][0-9]{2}$/, &1))
    start = epoch(binary_part(first, 3, 28), scale)

    {epochs, ["EOF" <> end_line]} =
      Enum.map_reduce(0..(count - 1), body, fn i, ["*" <> label | rows] ->
        time = epoch(label, scale)
        true = time == Epoch.add(start, 0, i * step)
        {positions, rest} = Enum.map_reduce(sats, rows, &position/2)
        {{time, Map.new(positions)}, rest}
      end)

    true = String.trim(end_line) == ""

    {:ok,
     %{
       version: <<version>>,
       time_system: system,
       frame: field(first, 46, 5),
       agency: field(first, 56, 4),
       epoch_count: count,
       interval_s: step / 1.0e15,
       satellites: sats,
       epochs: epochs
     }}
  rescue
    _ in [MatchError, ArgumentError, FunctionClauseError, KeyError, CaseClauseError] ->
      {:error, :invalid_sp3}
  end

  def parse(<<"#", _, "V", _::binary>>), do: {:error, :velocity_product}
  def parse(_), do: {:error, :invalid_sp3}

  defp field(line, start, size) do
    value = binary_part(line, start, size) |> String.trim()
    true = value != ""
    value
  end

  defp integer(s), do: s |> String.trim() |> String.to_integer()

  defp ticks(value) do
    [sec, frac] = String.split(value, ".")
    true = byte_size(frac) == 8 and String.match?(value, ~r/^\d+\.\d{8}$/)
    (String.to_integer(sec) * 100_000_000 + String.to_integer(frac)) * 10_000_000
  end

  defp epoch(label, scale) do
    [y, m, d, h, min, s] = String.split(label)
    [year, month, day, hour, minute] = Enum.map([y, m, d, h, min], &String.to_integer/1)
    date = {year, month, day}
    true = :calendar.valid_date(date) and hour in 0..23 and minute in 0..59
    seconds = :calendar.datetime_to_gregorian_seconds({date, {hour, minute, 0}}) - @origin
    fs = ticks(s)
    true = fs < 60_000_000_000_000_000
    Epoch.new!(seconds, fs, scale)
  end

  defp position(id, [
         <<"P", sat::binary-size(3), x::binary-size(14), y::binary-size(14), z::binary-size(14),
           clock::binary-size(14), flags::binary>>
         | rest
       ])
       when id == sat do
    xyz = {number(x), number(y), number(z)}
    m = flag(flags, 18, ?M)
    p = flag(flags, 19, ?P)

    record = %{
      position_km: if(xyz == {0, 0, 0}, do: nil, else: xyz),
      manoeuvre: m,
      predicted: p,
      clock_missing: missing_clock?(clock)
    }

    rest =
      case rest do
        ["EP" <> _ | tail] -> tail
        _ -> rest
      end

    {{id, record}, rest}
  end

  defp missing_clock?(clock) do
    case String.trim(clock) do
      "" -> true
      "999999" -> true
      s -> number(s) == 999_999.999999
    end
  end

  defp number(<<" ", rest::binary>>), do: number(rest)
  defp number(s), do: :erlang.binary_to_float(s)
  defp flag(s, i, _) when byte_size(s) <= i, do: false

  defp flag(s, i, expected) do
    case :binary.at(s, i) do
      32 -> false
      ^expected -> true
    end
  end
end
