defmodule Orbital.LifetimeTest do
  use ExUnit.Case, async: true
  alias Orbital.Lifetime
  alias Orbital.Lifetime.{Forecast, Decay}
  alias Orbital.Astro.ReferenceData.MsisWeather
  @epoch 852_033_600
  defp input(p) do
    %{
      "epoch_s" => @epoch,
      "orbit" => %{
        "perigee_km" => p,
        "apogee_km" => p,
        "inclination_deg" => 51.6,
        "raan_deg" => 23,
        "argument_of_perigee_deg" => 0
      },
      "mass_kg" => 100,
      "area_m2" => 1,
      "drag_coefficient" => 2.2
    }
  end

  test "the published monthly prediction is pinned and repeats by calendar month only after coverage" do
    f = Forecast.shipped()
    assert f.sha256 == "dc9b81dbe3a675bb6790e4236107a9711a131531fb7bc250444ea1473f0d57f2"
    assert length(f.rows) == 185
    w = Forecast.weather!(f, "nominal", @epoch + 100 * Decay.year())
    assert w.identity.synthetic_extension
    assert {:ok, {127.6, 127.6, 12.2}} = MsisWeather.lookup(w, w.origin)
    assert {:error, _} = MsisWeather.lookup(w, w.origin - 1)
    assert elem(elem(w.nodes, 185), 1) == elem(elem(w.nodes, 53), 1)
    assert_raise ArgumentError, fn -> Forecast.parse!("no table") end
    rows = File.read!("priv/dec2026.txt") |> String.split("\n") |> Enum.take(2)
    assert length(Forecast.parse!("TABLE 3\r\n" <> Enum.join(rows, "\r\n")).rows) == 2
    assert_raise ArgumentError, fn -> Forecast.parse!(Enum.join(Enum.reverse(rows), "\n")) end
  end

  test "censoring, versioned JSON and solar scenarios" do
    r = Lifetime.predict!(Map.put(input(550), "horizon_years", 0.05))
    assert r["schema"] == "orbit_lifetime.v1"
    assert JSON.decode!(JSON.encode!(r)) == r
    assert map_size(r["cases"]) == 3

    for {_, row} <- r["cases"] do
      assert row["status"] == "censored"
      assert row["lifetime_s"] == nil and row["reentry_epoch_s"] == nil
      assert row["lower_bound_s"] == r["horizon_s"]
      assert List.last(row["samples"])["elapsed_s"] == r["horizon_s"]
      assert row["density_evaluations"] >= 24 * row["steps"]
    end
  end

  test "forecast beyond the analytic Sun endpoint retains actual UTC weather" do
    r =
      input(800)
      |> Map.merge(%{"epoch_s" => 3_155_716_700, "horizon_years" => 0.04})
      |> Lifetime.predict!()

    assert r["cases"]["nominal"]["weather"]["synthetic_extension"]
    assert r["cases"]["nominal"]["steps"] > 1
  end

  test "caller profiles and prepared weather agree and require complete coverage" do
    nodes = [
      [@epoch, 100, 100, 10],
      [@epoch + 86400, 170, 150, 20],
      [@epoch + 864_000, 110, 120, 12]
    ]

    args = Map.put(input(400), "horizon_years", 10 / 365.25)
    a = Lifetime.predict!(Map.put(args, "cases", %{"custom" => nodes}))
    b = Lifetime.predict!(args, weather: %{"custom" => MsisWeather.profile!(nodes)})
    assert a["cases"] == b["cases"]

    assert_raise ArgumentError, fn ->
      Lifetime.predict!(args, weather: %{"custom" => MsisWeather.profile!(tl(nodes))})
    end
  end

  test "the time presets pass for a fast decay, with a flagged terminal interval" do
    for preset <- ["5_year", "25_year"] do
      r =
        input(200)
        |> Map.merge(%{"cases" => %{"nominal" => "moderate"}, "max_years" => preset})
        |> Lifetime.disposal!()

      assert r["compliant"] and is_nil(r["remedies"])
      row = r["cases"]["nominal"]
      assert row["margin_s"] == r["horizon_s"] - row["lifetime_s"]
      assert row["terminal_estimate"]
      assert row["first_breakdown"]["elapsed_s"] < row["lifetime_s"]
      assert_in_delta List.last(row["samples"])["perigee_km"], 120, 1.0e-5
    end
  end

  test "all-case search reports both bracket and infeasible area" do
    args =
      input(255)
      |> Map.merge(%{
        "cases" => %{"nominal" => "high", "quiet" => "low"},
        "max_years" => 0.1 / 365.25,
        "governing" => "all",
        "reentry_km" => 250
      })

    d = Lifetime.disposal!(args)
    refute d["compliant"]
    assert is_nil(d["cases"]["quiet"]["margin_s"])
    assert d["remedies"]["effective_area_m2"]["status"] == "infeasible"
    bracket = d["remedies"]["delta_v_m_s"]
    assert bracket["passing"] > bracket["failing"]
    assert bracket["passing"] - bracket["failing"] <= bracket["tolerance"]
  end

  test "reject invalid domain and ambiguous inputs" do
    for patch <- [
          %{"mass_kg" => 0},
          %{"area_m2" => 10},
          %{"cases" => %{}},
          %{"horizon_years" => 0},
          %{"epoch_s" => 650_000_000},
          %{"reentry_km" => 100},
          %{"unknown" => 1}
        ] do
      assert_raise ArgumentError, fn -> Lifetime.predict!(Map.merge(input(500), patch)) end
    end

    for p <- [119, 120, 2001],
        do: assert_raise(ArgumentError, fn -> Lifetime.predict!(input(p)) end)
  end
end
