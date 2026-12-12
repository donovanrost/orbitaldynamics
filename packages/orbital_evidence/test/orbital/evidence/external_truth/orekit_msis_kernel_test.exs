defmodule Orbital.Evidence.ExternalTruth.OrekitMsisKernelTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Environment.NRLMSISE00

  @csv Path.expand(
         "../../../../priv/validation/external_truth/orekit_13_1_7_msis/kernel.csv",
         __DIR__
       )

  test "empirical drag density over the Orekit activity and altitude grid" do
    rows = @csv |> File.read!() |> String.split("\n", trim: true) |> tl()
    assert length(rows) == 64

    for row <- rows do
      [day, sec, z, lat, lon, lst, center, flux, ap, storm, ref] =
        row
        |> String.split(",")
        |> Enum.map(fn text ->
          {x, ""} = Float.parse(text)
          x
        end)

      input = if storm == 1, do: {ap, ap, ap / 2, ap / 4, ap / 8, ap / 16, ap / 32}, else: ap
      result = NRLMSISE00.evaluate(trunc(day), sec, z, lat, lon, lst, center, flux, input)
      # At the exact He and O turbopause cutoffs NRL includes the correction.
      # Orekit 13.1.7 uses a strict inequality (fixed in 13.1.8).
      tolerance =
        case z do
          200.0 -> 3.3e-7
          300.0 -> 4.0e-4
          _ -> 1.0e-12
        end

      assert_in_delta result.density_kg_m3 / ref, 1.0, tolerance
    end
  end

  test "CSSI lookup across slot, forecast, and monthly interpolation transitions" do
    alias Orbital.Astro.ReferenceData
    alias ReferenceData.MsisWeather
    dir = Path.dirname(@csv)

    {:ok, input} =
      ReferenceData.ingest(:celestrak_sw_csv, File.read!(Path.join(dir, "synthetic_weather.csv")),
        source: "synthetic"
      )

    {:ok, weather} = MsisWeather.prepare(input)
    rows = File.read!(Path.join(dir, "lookup.csv")) |> String.split("\n", trim: true)
    assert length(rows) == 63

    for row <- rows do
      [day, offset | columns] = String.split(row, ",")

      t =
        Date.diff(Date.from_iso8601!(day), ~D[2000-01-01]) * 86400 - 43200 +
          String.to_integer(offset)

      {:ok, {flux, center, ap}} = MsisWeather.lookup(weather, t)
      actual = [flux, center | Tuple.to_list(ap)]
      expected = Enum.map(columns, &String.to_float/1)

      for {a, b} <- Enum.zip(actual, expected) do
        assert_in_delta a,
                        b,
                        if(t <= weather.cutover, do: 0.0, else: 5.0e-13),
                        "#{row} expected #{b}, got #{a}"
      end
    end
  end
end
