defmodule Orbital.Lifetime.ReentryTest do
  use ExUnit.Case, async: true
  alias Orbital.Lifetime

  alias Orbital.Lifetime.{
    Orbit,
    Reentry.Ensemble,
    Reentry.Flight,
    Reentry.Footprint,
    Reentry.Terminal
  }

  alias Orbital.Foundation.{Epoch, Matrix}
  alias Orbital.Astro.EarthOrientation.Timeline
  @t 852_033_600
  @orbit %{
    "perigee_km" => 125,
    "apogee_km" => 125,
    "inclination_deg" => 51.6,
    "raan_deg" => 23,
    "argument_of_perigee_deg" => 40,
    "mean_argument_of_latitude_deg" => 40
  }
  @input %{
    "epoch_s" => @t,
    "orbit" => @orbit,
    "mass_kg" => 100,
    "area_m2" => 2,
    "drag_coefficient" => 2.2,
    "cases" => %{"nominal" => "moderate"}
  }

  test "direct entry, phase wrap, aligned endpoints and JSON round trip" do
    for i <- [0.5, 51.6] do
      {s, state, closure} =
        Flight.initial(
          %{@orbit | "mean_argument_of_latitude_deg" => -179.999, "inclination_deg" => i},
          @t
        )

      assert abs(Orbit.wrap(Orbit.mean(state, true).u - s.u)) < 1.0e-6
      assert closure["a"] < 0.001
      assert closure["node"] <= 1.0e-6
    end

    report = Lifetime.reentry!(@input)
    assert JSON.decode!(JSON.encode!(report)) == report
    assert report["sampled"] == nil
    assert report["nominal"]["handoff"]["mode"] == "direct"
    assert report["nominal"]["status"] == "reentered"
    track = report["footprint"]["track"]
    assert hd(track)["epoch_s"] == report["heuristic"]["lower_epoch_s"]
    assert List.last(track)["epoch_s"] == report["heuristic"]["upper_epoch_s"]

    assert Enum.all?(Enum.chunk_every(track, 2, 1, :discard), fn [x, y] ->
             y["epoch_s"] - x["epoch_s"] <= 30.000001
           end)

    center = Enum.find(track, &(&1["epoch_s"] == report["nominal"]["reentry_epoch_s"]))
    assert_in_delta center["latitude_deg"], report["nominal"]["point"]["latitude_deg"], 1.0e-7
    assert_in_delta center["longitude_deg"], report["nominal"]["point"]["longitude_deg"], 1.0e-7
  end

  test "independent PyERFA 2.0.1.5 circular track, frame bias and geodetic coordinates" do
    # c2t06a(UT1=UTC, TT=UTC+69.184) times transpose(bp00.rb), then gc2gd(1).
    state = %{
      position_km: {4200.0, -1200.0, 4800.0},
      velocity_km_s: {1.0, 7.0, 1.0},
      epoch: Epoch.new!(@t, :utc)
    }

    h = %{"lower_epoch_s" => @t - 900, "upper_epoch_s" => @t + 900}
    fp = Footprint.build(state, h, nil, Timeline.nominal())

    for {j, lon, lat} <- [
          {0, -175.35558655, 13.33136366},
          {30, -116.06903352, 48.03038186},
          {60, -41.88582030, 27.59112080}
        ] do
      p = Enum.at(fp["track"], j)
      assert_in_delta p["latitude_deg"], lat, 1.0e-7
      assert_in_delta p["longitude_deg"], lon, 1.0e-7
    end

    {_, _, z} = Terminal.geodetic(Timeline.nominal(), @t, state.position_km)
    assert_in_delta z, 123.6328396265, 1.0e-6
    wide = Footprint.build(state, %{h | "upper_epoch_s" => @t + 90000}, nil, Timeline.nominal())
    assert wide["coverage"] == "envelope"
    assert is_nil(wide["track"])
    assert wide["latitude_envelope"]["max_deg"] > 48.03
  end

  test "conditional weather, state draws, drag and residual time reproduce across workers" do
    cov = Matrix.identity(6) |> Enum.map(fn [x | _] -> [x * 1.0e-6, 0, 0, 0, 0, 0] end)

    u = %{
      "drag_log_sigma" => 0.03,
      "time_log_sigma" => 0.05,
      "samples" => 6,
      "seed" => 42,
      "state_covariance" => cov,
      "weather_weights" => %{"quiet" => 1}
    }

    a =
      Map.merge(@input, %{
        "cases" => %{"nominal" => "moderate", "quiet" => "low"},
        "uncertainty" => u
      })

    r = Lifetime.reentry!(a, max_concurrency: 1)
    assert r === Lifetime.reentry!(a, max_concurrency: 3)
    assert Enum.map(r["sensitivities"], & &1["source"]) == ~w(weather drag time state)
    assert r["footprint"]["basis"] == "sampled"

    for d <- r["sampled"]["draws"] do
      assert d["case"] == "quiet"
      assert d["physical_epoch_s"] != d["adjusted_epoch_s"]
      assert abs(d["point"]["latitude_deg"]) <= r["footprint"]["latitude_envelope"]["max_deg"]
    end

    assert [nil, _] = r["sampled"]["percentiles"]["p05"]["interval_95_epoch_s"]
  end

  test "binomial central ranks and exact half-sample shifts" do
    p = Ensemble.percentiles(Enum.to_list(1..200))

    assert p["p50"] == %{
             "epoch_s" => 100,
             "interval_95_epoch_s" => [86, 115],
             "full_minus_half_s" => 50
           }

    assert p["p05"]["interval_95_epoch_s"] == [4, 17]
    assert p["p95"]["interval_95_epoch_s"] == [184, 197]
  end

  test "horizon censoring suppresses the forecast and statistics" do
    for p <- [125, 500] do
      a =
        Map.merge(@input, %{
          "orbit" => %{@orbit | "perigee_km" => p, "apogee_km" => p},
          "horizon_years" => 1.0e-6,
          "uncertainty" => %{"time_log_sigma" => 0.1, "samples" => 4}
        })

      r = Lifetime.reentry!(a)
      assert r["nominal"]["status"] == "censored"
      assert r["sampled"]["censored"] == 4
      assert is_nil(r["sampled"]["percentiles"])
      assert is_nil(r["heuristic"])
      assert is_nil(r["footprint"])
    end
  end

  test "censored draws do not silently substitute the nominal heuristic" do
    u = %{"samples" => 20, "drag_log_sigma" => 0.5}
    nominal = Lifetime.reentry!(@input)["nominal"]["remaining_s"]
    a = Map.merge(@input, %{"horizon_years" => 1.05 * nominal / 31_557_600, "uncertainty" => u})
    r = Lifetime.reentry!(a)
    assert r["sampled"]["censored"] in 1..19
    assert is_map(r["heuristic"])
    assert is_nil(r["sampled"]["percentiles"])
    assert is_nil(r["footprint"])
  end

  test "a high interface forces a direct start even at low predicted loss" do
    a =
      Map.merge(@input, %{
        "orbit" => %{@orbit | "perigee_km" => 165, "apogee_km" => 165},
        "interface_km" => 150,
        "handoff_loss_km" => 100,
        "horizon_years" => 1.0e-6
      })

    assert Lifetime.reentry!(a)["nominal"]["handoff"]["mode"] == "direct"
  end

  test "reject ambiguous and invalid inputs" do
    for change <- [
          %{"orbit" => Map.delete(@orbit, "mean_argument_of_latitude_deg")},
          %{"interface_km" => 150},
          %{"uncertainty" => %{"state_covariance" => [[1]]}},
          %{"uncertainty" => %{"weather_weights" => %{"x" => 1}}},
          %{"cases" => %{"low" => "low"}},
          %{"horizon_years" => 99}
        ] do
      assert_raise ArgumentError, fn -> Lifetime.reentry!(Map.merge(@input, change)) end
    end

    mean = Map.delete(@orbit, "mean_argument_of_latitude_deg")
    assert_raise ArgumentError, fn -> Lifetime.fit_drag!([{@t, mean}]) end
    assert_raise ArgumentError, fn -> Lifetime.fit_drag!(for k <- 0..2, do: {@t + k, mean}) end
  end
end
