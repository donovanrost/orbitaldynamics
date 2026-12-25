defmodule Orbital.Astro.EarthOrientation.C04 do
  @moduledoc false
  alias Orbital.Foundation.LeapSeconds

  @columns ~S|YR MM DD HH MJD x(") y(") UT1-UTC(s) dX(") dY(") xrt("/day) yrt("/day) LOD(s) x Er y Er UT1-UTC Er dX Er dY Er xrt Er yrt Er LOD Er|
  # The published 0h series uses paired zero placeholders through 1983-12-31.
  @pole_offsets_start Date.diff(~D[1984-01-01], ~D[1858-11-17])
  def pole_offsets_start_mjd, do: @pole_offsets_start

  def parse(bytes, leaps \\ nil) do
    lines = bytes |> String.trim_trailing() |> :binary.split("\n", [:global])
    {header, body} = Enum.split_while(lines, &String.starts_with?(&1, "#"))

    with true <-
           Enum.any?(
             header,
             &Regex.match?(~r/EOP \(IERS\) 20 C04 TIME SERIES.*sampled at 0h UTC\s*$/, &1)
           ),
         true <-
           Enum.any?(
             header,
             &Regex.match?(~r/Reference Precession-Nutation Model: IAU 2000\s*$/, &1)
           ),
         true <- Enum.any?(header, fn l -> String.split(l) == ["#" | String.split(@columns)] end) do
      body
      |> Enum.with_index(length(header) + 1)
      |> Enum.reduce_while({nil, nil, [], []}, &record(&1, &2, leaps))
      |> finish()
    else
      false -> {:error, :unsupported_c04_header}
    end
  end

  defp record({line, n}, {first, prev, rows, errors}, leaps) do
    with [ys, ms, ds, "0", mjds | data] <- String.split(line),
         {y, ""} <- Integer.parse(ys),
         {m, ""} <- Integer.parse(ms),
         {d, ""} <- Integer.parse(ds),
         {:ok, date} <- Date.new(y, m, d),
         day = Date.diff(date, ~D[1858-11-17]),
         {mjd, ""} when mjd == day <- Float.parse(mjds),
         true <- is_nil(prev) or day == prev + 1,
         [x, y, dut, dx, dy, _xr, _yr, lod | sigmas] = values <- Enum.map(data, &decimal/1),
         true <-
           length(sigmas) == 8 and
             Enum.all?(values, &is_float/1),
         true <- Enum.all?(sigmas, fn v -> v >= 0 end),
         true <- abs(dut) < 0.9 or (day < 41317 and abs(dut) < 10) do
      if day < 41317 do
        {:cont, {first || day, day, rows, errors}}
      else
        offset = LeapSeconds.tai_minus_utc((day - 51544.5) * 86400, leaps)

        pole_quality =
          if day < @pole_offsets_start and dx == 0 and dy == 0, do: :absent, else: :observed

        row =
          {dut - offset, x, y, dx * 1000, dy * 1000, lod, :observed, :observed, pole_quality,
           offset}

        [sx, sy, sut, sdx, sdy, sxr, syr, slod] = sigmas

        packed =
          for v <- [sx, sy, sut, slod, sdx * 1000, sdy * 1000, sxr, syr],
              into: <<>>,
              do: <<v::float-big-64>>

        {:cont, {first || day, day, [{day, row} | rows], [packed | errors]}}
      end
    else
      _ -> {:halt, {:error, {:invalid_c04_record, n}}}
    end
  end

  # Published Fortran F12 fields have fixed-point decimal notation.
  defp decimal(s) when byte_size(s) <= 12 do
    if :binary.match(s, ["e", "E"]) == :nomatch, do: :erlang.binary_to_float(s)
  rescue
    ArgumentError -> :invalid
  end

  defp decimal(_), do: :invalid

  defp finish({first, last, [_, _ | _] = rows, errors}),
    do:
      {:ok, Enum.reverse(rows),
       %{file_span: [first, last], sigmas: errors |> Enum.reverse() |> IO.iodata_to_binary()}}

  defp finish({:error, _} = error), do: error
  defp finish(_), do: {:error, :insufficient_usable_c04_samples}
end
