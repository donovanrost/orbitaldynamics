defmodule Orbital.Astro.Environment.MsisWeatherTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.ReferenceData
  alias ReferenceData.MsisWeather
  defp epoch(date), do: Date.diff(date, ~D[2000-01-01]) * 86400 - 43200

  defp weather do
    [header, row | _] =
      File.read!("test/fixtures/reference_data/synthetic_sw.csv")
      |> String.split("\n", trim: true)

    rows =
      for i <- 0..10 do
        cells = row |> String.split(",") |> List.to_tuple()
        utc = Date.add(~D[2016-12-25], i)

        cells =
          %{
            0 => Date.to_iso8601(utc),
            24 => Integer.to_string(100 + i),
            26 => if(i < 9, do: "OBS", else: "PRD"),
            27 => "150"
          }
          |> Enum.reduce(cells, fn {pos, v}, acc -> put_elem(acc, pos, v) end)

        Enum.reduce(Enum.with_index([0, 2, 3, 4, 5, 6, 7, 9], 12), cells, fn {v, pos}, acc ->
          put_elem(acc, pos, to_string(v))
        end)
        |> Tuple.to_list()
        |> Enum.join(",")
      end

    {:ok, data} =
      ReferenceData.ingest(:celestrak_sw_csv, Enum.join([header | rows], "\n"),
        source: "synthetic",
        retrieved_at: ~U[2017-01-03 12:00:00Z]
      )

    {:ok, table} = MsisWeather.prepare(data)
    table
  end

  test "six-hour calendar lag crosses the leap without moving to the next Ap slot" do
    t = epoch(~D[2017-01-01]) + 10799
    w = weather()
    assert {:ok, {106.0, 150.0, {4, 0, 9, 7, 6, 4.5, 4.5}}} = MsisWeather.lookup(w, t)
    assert {:ok, {106.0, 150.0, {4, 2, 0, 9, 7, 4.5, 4.5}}} = MsisWeather.lookup(w, t + 1)
    assert %{observed: 1} = MsisWeather.exposure(w, t, t + 1)

    assert {:error, {:outside_space_weather_coverage, _}} =
             MsisWeather.validate_span(w, epoch(~D[2016-12-25]), t)
  end

  test "forecast uses daily Ap while preceding-day flux retains its observed provenance" do
    w = weather()
    t = epoch(~D[2017-01-03])
    assert {:ok, {108.0, 150.0, 4}} = MsisWeather.model_inputs(w, t)
    assert %{observed: 60, predicted_daily: 60} = MsisWeather.exposure(w, t, t + 60)
  end
end
