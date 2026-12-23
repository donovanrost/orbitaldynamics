defmodule OrbitalDynamics.ReentryTest do
  use ExUnit.Case, async: true

  alias Orbital.{
    Sgp4,
    Lifetime,
    OrbitData.Tle,
    Astro.EarthOrientation.Timeline,
    Astro.ReferenceData.MsisWeather
  }

  alias Orbital.Foundation.{Frame, Epoch}
  @decay Date.diff(~D[2026-01-22], ~D[2000-01-01]) * 86400 - 43200 + 22 * 3600 + 31 * 60

  @tag :integration
  @tag timeout: 300_000
  test "historical GP states in J2000 feed drag fitting and reentry prediction" do
    rows = File.read!("test/fixtures/reentry/weather.json") |> JSON.decode!()
    w = %{"nominal" => MsisWeather.profile!(rows)}

    states =
      File.read!("test/fixtures/reentry/59681.tle")
      |> String.split("\n", trim: true)
      |> Enum.chunk_every(2)
      |> Enum.map(&state/1)

    for days <- [7, 3, 1] do
      history =
        Enum.take_while(states, fn {t, _} -> t <= @decay - days * 86400 end) |> Enum.take(-5)

      fit = Lifetime.fit_drag!(history, weather: w)
      assert length(fit["residuals_km"]) == 4
      refute fit["at_bound"]
      {t, orbit} = List.last(history)
      b = fit["effective_cd_area_mass_m2_kg"]

      a = %{
        "epoch_s" => t,
        "orbit" => orbit,
        "horizon_years" => 16 / 365.25,
        "mass_kg" => 1,
        "drag_coefficient" => 5,
        "area_m2" => b / 5
      }

      r = Lifetime.reentry!(a, weather: w)
      assert r["nominal"]["status"] == "reentered"
      h = r["heuristic"]
      error = (r["nominal"]["reentry_epoch_s"] - @decay) / (@decay - t)
      covered = h["lower_epoch_s"] <= @decay and @decay <= h["upper_epoch_s"]

      if System.get_env("REENTRY_METRICS"),
        do: IO.inspect({days, (@decay - t) / 86400, b, error, covered})

      assert covered
      assert abs(error) < 0.25
    end
  end

  defp state(lines) do
    {:ok, record} = Tle.decode(Enum.join(lines, "\n"))
    {:ok, model} = Sgp4.init(record.elements)
    epoch = record.elements.epoch

    {:ok, s} =
      Sgp4.state_at(model, epoch, frame: Frame.earth_inertial_j2000(), policy: Timeline.nominal())

    {Epoch.to_seconds(epoch),
     %{
       "position_km" => Tuple.to_list(s.position_km),
       "velocity_km_s" => Tuple.to_list(s.velocity_km_s)
     }}
  end
end
