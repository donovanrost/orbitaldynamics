defmodule Orbital.Astro.Environment.MsisWeatherTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.ReferenceData
  alias ReferenceData.MsisWeather
  defp epoch(date), do: Date.diff(date, ~D[2000-01-01]) * 86400 - 43200

  defp weather(start \\ ~D[2016-12-25], count \\ 11, observed \\ 9) do
    [header, row | _] =
      File.read!("test/fixtures/reference_data/synthetic_sw.csv")
      |> String.split("\n", trim: true)

    rows =
      for i <- 0..(count - 1) do
        cells = row |> String.split(",") |> List.to_tuple()
        utc = Date.add(start, i)

        cells =
          %{
            0 => Date.to_iso8601(utc),
            24 => Integer.to_string(100 + rem(i, 20)),
            26 => if(i < observed, do: "OBS", else: "PRD"),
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

  test "constant indices have canonical evidence and retain the kernel's Ap mode" do
    for {input, model, evidence} <- [
          {4, 4.0, 4.0},
          {{4, 5, 6, 7, 8, 9, -0.0}, {4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 0.0},
           [4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 0.0]}
        ] do
      assert {:ok, weather} = MsisWeather.constant(105, 107, input)

      assert weather.identity === %{
               convention: "nrlmsise00.constant_indices.v1",
               kind: :constant_indices,
               f107: 105.0,
               f107a: 107.0,
               ap: evidence
             }

      assert MsisWeather.model_inputs(weather, 0) === {:ok, {105.0, 107.0, model}}
      assert MsisWeather.constant(105.0, 107.0, model) === {:ok, weather}
    end
  end

  test "constant indices reject invalid flux, Ap ranges and storm shapes" do
    for {f, c, ap} <- [
          {0, 107, 4},
          {105, -1, 4},
          {105, 107, -1},
          {105, 107, 401},
          {105, 107, {4}},
          {105, 107, {4, 5, 6, 7, 8, 9, nil}}
        ] do
      assert {:error, :invalid_constant_space_weather} = MsisWeather.constant(f, c, ap)
    end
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

  test "both stage limits select the correct Ap at every three-hour edge on continuous clocks" do
    alias Orbital.Astro.Environment.{Atmosphere, EphemerisTime, MsisAtmosphere}
    alias Orbital.Foundation.Epoch

    start = ~D[2014-12-28]
    first = epoch(~D[2015-01-01])
    last = epoch(~D[2018-01-01])
    count = Date.diff(~D[2018-01-02], start) + 1
    table = weather(start, count, count)
    ap = {0, 2, 3, 4, 5, 6, 7, 9}

    for scale <- [:tai, :tt, :tdb] do
      origin = Epoch.convert!(Epoch.new!(first, :utc), scale)
      config = [weather: table, body_frame: {:uniform_rotation, origin, 0, 7.292115e-5}]
      assert {:ok, p} = Atmosphere.prepare(MsisAtmosphere, config, origin)

      for edge <- first..last//10800 do
        converted = Epoch.convert!(Epoch.new!(edge, :utc), scale).seconds_since_j2000
        stop = Atmosphere.next_change(p, converted - 2, converted + 2)
        after_stop = EphemerisTime.next_float(stop)
        assert Atmosphere.next_change(p, after_stop, stop) == stop
        assert Atmosphere.next_change(p, stop, stop - 1) == nil
        slot = rem(div(edge - first, 10800), 8)
        assert stage_ap(p, stop) == elem(ap, slot)
        assert stage_ap(p, EphemerisTime.previous_float(stop)) == elem(ap, rem(slot + 7, 8))

        if edge == epoch(~D[2017-01-01]) do
          assert stage_ap(p, stop - 0.75) == 9
          assert stage_ap(p, stop - 0.25) == 9
        end
      end

      assert {:ok, stage} = Atmosphere.stage(p, origin.seconds_since_j2000, nil)

      for z <- [1500, 5000, 36000] do
        pos = {6378.137 + z, 0, 0}
        density = MsisAtmosphere.density(stage, pos)
        assert is_float(density) and density > 0
        assert {:ok, {_, _, _}} = MsisAtmosphere.density_gradient(stage, pos)
      end

      assert {:error, {:outside_atmosphere_altitude, _}} =
               MsisAtmosphere.density(stage, {6300, 0, 0})
    end
  end

  defp stage_ap(p, t) do
    assert {:ok, %{inputs: {_, _, {_, _, indices}, _}}} =
             Orbital.Astro.Environment.Atmosphere.stage(p, t, nil)

    elem(indices, 1)
  end

  test "forecast uses daily Ap while preceding-day flux retains its observed provenance" do
    w = weather()
    t = epoch(~D[2017-01-03])
    assert {:ok, {108.0, 150.0, 4}} = MsisWeather.model_inputs(w, t)
    assert %{observed: 60, predicted_daily: 60} = MsisWeather.exposure(w, t, t + 60)
  end
end
