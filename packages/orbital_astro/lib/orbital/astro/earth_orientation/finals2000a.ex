defmodule Orbital.Astro.EarthOrientation.Finals2000A do
  @moduledoc "Shared fixed-width IERS finals and finals2000A rows. Series binds the pole columns to the selected model."
  # https://maia.usno.navy.mil/ser7/readme.finals uses the same layout.
  # Fixed columns from https://maia.usno.navy.mil/ser7/readme.finals2000A
  alias Orbital.Foundation.{Epoch, LeapSeconds, Utc}

  @doc "Select complete, byte-exact daily records including both outer cubic support nodes."
  def excerpt(bytes, first, last) when is_binary(bytes) do
    with {:ok, start} <- Epoch.convert(first, :tai),
         {:ok, stop} <- Epoch.convert(last, :tai),
         true <- Epoch.compare(start, stop) != :gt,
         {:ok, a} <- Utc.from_tai(start),
         {:ok, b} <- Utc.from_tai(stop) do
      left = a.day - 1
      right = b.day + if(b.second == 0 and b.femtoseconds == 0, do: 1, else: 2)

      # Keep line endings (including a missing final newline) in the digest.
      rows =
        for [record, day] <- Regex.scan(~r/^.{7}(\d{5})\.00[^\n]*\n?/m, bytes),
            mjd = String.to_integer(day),
            mjd in left..right,
            do: {mjd, record}

      if length(rows) == right - left + 1 and
           Enum.map(rows, &elem(&1, 0)) == Enum.to_list(left..right),
         do: {:ok, Enum.map_join(rows, &elem(&1, 1))},
         else: {:error, :missing_interpolation_support}
    else
      false -> {:error, :invalid_orientation_span}
      error -> error
    end
  end

  def parse(bytes, columns, leaps \\ nil)
      when is_binary(bytes) and columns in [:bulletin_a, :bulletin_b] do
    bytes
    |> :binary.split("\n", [:global])
    |> Enum.map(&String.trim_trailing(&1, "\r"))
    |> Enum.reverse()
    |> Enum.drop_while(&(&1 == ""))
    |> Enum.reverse()
    |> Enum.with_index(1)
    |> Enum.reduce_while({[], nil, false, []}, fn {line, n}, {rows, previous, tail?, errors} ->
      with {:ok, day} <- date(line),
           true <- previous == nil or day == previous + 1,
           {:ok, sample} <- sample(String.pad_trailing(line, 185), day, columns, leaps) do
        case sample do
          nil -> {:cont, {rows, day, true, errors}}
          _ when tail? -> {:halt, {:error, {:interior_gap, n}}}
          {row, sigma} -> {:cont, {[{day, row} | rows], day, false, [sigma | errors]}}
        end
      else
        false -> {:halt, {:error, {:nonconsecutive_mjd, n}}}
        {:error, reason} -> {:halt, {:error, {reason, n}}}
      end
    end)
    |> case do
      {rows, _, _, errors} when length(rows) >= 2 ->
        {:ok, Enum.reverse(rows), %{sigmas: IO.iodata_to_binary(Enum.reverse(errors))}}

      {_, _, _, _} ->
        {:error, :insufficient_eop_samples}

      error ->
        error
    end
  end

  defp date(
         <<yy::binary-size(2), mm::binary-size(2), dd::binary-size(2), " ", mjd::binary-size(8),
           _::binary>>
       ) do
    with {value, ""} <- Float.parse(String.trim(mjd)),
         true <- value == trunc(value) and value >= 0 and value <= 1_000_000,
         date <- Date.add(~D[1858-11-17], trunc(value)),
         true <-
           [{rem(date.year, 100), ""}, {date.month, ""}, {date.day, ""}] ==
             Enum.map([yy, mm, dd], &Integer.parse(String.trim(&1))) do
      {:ok, trunc(value)}
    else
      _ -> {:error, :invalid_mjd_date}
    end
  end

  defp date(_), do: {:error, :invalid_mjd_date}

  defp sample(line, day, set, leaps) do
    {start, size} = if set == :bulletin_a, do: {16, 118}, else: {134, 51}

    if String.trim(binary_part(line, start, size)) == "" do
      {:ok, nil}
    else
      with {:ok, {pm, ut, cp, xp, yp, dut, lod, dx, dy}} <- fields(line, set),
           true <- is_number(xp) and is_number(yp) and is_number(dut) and abs(dut) < 0.9,
           true <- pm in [:observed, :predicted] and ut in [:observed, :predicted],
           true <-
             (is_number(dx) and is_number(dy) and cp in [:observed, :predicted]) or
               (dx == nil and dy == nil and cp == :absent),
           {:ok, sigma} <- errors(line, set),
           offset when is_integer(offset) <-
             LeapSeconds.tai_minus_utc((day - 51544.5) * 86400, leaps) do
        {:ok, {{dut - offset, xp, yp, dx || 0.0, dy || 0.0, lod, ut, pm, cp, offset}, sigma}}
      else
        _ -> {:error, :invalid_eop_record}
      end
    end
  end

  defp errors(_, :bulletin_b), do: {:ok, <<>>}

  defp errors(line, :bulletin_a) do
    with {:ok, [x, y, ut, lod, dx, dy] = values} <-
           numbers(line, [{27, 9}, {46, 9}, {68, 10}, {86, 7}, {106, 9}, {125, 9}]),
         true <- Enum.all?(values, &(is_nil(&1) or &1 >= 0)) do
      {:ok,
       for(
         v <- [x, y, ut, lod && lod / 1000, dx, dy],
         into: <<>>,
         do: <<v || -1.0::float-big-64>>
       )}
    end
  end

  defp fields(line, :bulletin_a) do
    with {:ok, [xp, yp, dut, lod, dx, dy]} <-
           numbers(line, [{18, 9}, {37, 9}, {58, 10}, {79, 7}, {97, 9}, {116, 9}]) do
      {:ok,
       {flag(line, 16), flag(line, 57), flag(line, 95), xp, yp, dut, lod && lod / 1000, dx, dy}}
    end
  end

  defp fields(line, :bulletin_b) do
    with {:ok, [xp, yp, dut, dx, dy]} <-
           numbers(line, [{134, 10}, {144, 10}, {154, 11}, {165, 10}, {175, 10}]) do
      cp = if dx == nil and dy == nil, do: :absent, else: :observed
      {:ok, {:observed, :observed, cp, xp, yp, dut, nil, dx, dy}}
    end
  end

  defp flag(line, i) do
    case :binary.at(line, i) do
      ?I -> :observed
      ?P -> :predicted
      32 -> :absent
      _ -> :invalid
    end
  end

  defp numbers(line, cols) do
    Enum.reduce_while(cols, [], fn {i, n}, acc ->
      case String.trim(binary_part(line, i, n)) do
        "" ->
          {:cont, [nil | acc]}

        s ->
          case decimal(s) do
            v when is_float(v) -> {:cont, [v | acc]}
            _ -> {:halt, :invalid}
          end
      end
    end)
    |> case do
      :invalid -> {:error, :invalid_number}
      values -> {:ok, Enum.reverse(values)}
    end
  end

  # The fixed-width grammar allows an omitted leading zero but no exponent.
  defp decimal("." <> rest), do: decimal("0." <> rest)
  defp decimal("-." <> rest), do: decimal("-0." <> rest)
  defp decimal("+." <> rest), do: decimal("+0." <> rest)

  defp decimal(s) do
    if :binary.match(s, ["e", "E"]) == :nomatch, do: :erlang.binary_to_float(s)
  rescue
    ArgumentError -> :invalid
  end
end
