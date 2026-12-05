defmodule OrbitalDynamics.MissionAnalysis.SampledScreenTest do
  use ExUnit.Case, async: true
  alias OrbitalDynamics.MissionAnalysis.{ReferenceMission, SampledScreen}
  alias OrbitalDynamics.MissionAnalysis.Models.Imaging

  test "keeps grazing and exact-duration windows and splits on a failed sample or excessive gap" do
    r = %{
      model: Imaging,
      segment: nil,
      subject: %{altitude_km: 0, latitude_deg: 0, longitude_deg: 0},
      starts_at_s: 0,
      ends_at_s: 20,
      duration_s: 20
    }

    geometry = fn xs -> {1000, Enum.map(xs, fn {t, x} -> {t, {x, 300, 0}, 0, 1.0e-6} end)} end

    borderline = geometry.([{0, 1000}, {10, 999.9999999}, {20, 1000}])
    assert SampledScreen.reject(borderline, r, 10) == nil
    assert SampledScreen.reject(borderline, r, 9)["samples_in_request_window"] == 3
    assert SampledScreen.reject(geometry.([{0, 1010}, {10, 900}, {20, 1010}]), r, 20)

    assert SampledScreen.reject(borderline, %{r | starts_at_s: 30, ends_at_s: 50}, 10)[
             "samples_in_request_window"
           ] == 0
  end

  test "elevated targets use exhaustive evaluation and invalid payloads still fail" do
    base = ReferenceMission.load!("priv/studies/reference_imaging.json")
    [r] = base["requests"]
    [a] = base["assets"]
    r = %{r | "target" => %{r["target"] | "altitude_km" => 1}}
    cfg = %{base | "requests" => [r]}

    assert ReferenceMission.run!(cfg, include_samples: false, screen_pairs: true) ==
             ReferenceMission.run!(cfg, include_samples: false)

    broken = %{a | "payloads" => %{"imaging" => %{}}}

    assert_raise ArgumentError, fn ->
      ReferenceMission.run!(%{base | "assets" => [broken]},
        include_samples: false,
        screen_pairs: true
      )
    end
  end

  test "screened and exhaustive reports agree on every modeled scheduling outcome" do
    for model <- ["illumination", "imaging"] do
      base = ReferenceMission.load!("priv/studies/reference_#{model}.json")
      [req] = base["requests"]
      polar = %{req | "id" => "polar", "target" => %{req["target"] | "latitude_deg" => 90}}

      later = %{
        req
        | "id" => "outside",
          "starts_at_s" => base["epoch_s"] + 8000,
          "ends_at_s" => base["epoch_s"] + 9000
      }

      cfg = %{base | "requests" => [req, polar, later]}
      full = ReferenceMission.run!(cfg, include_samples: false)
      filtered = ReferenceMission.run!(cfg, include_samples: false, screen_pairs: true)
      assert Map.delete(filtered, "analyses") == Map.delete(full, "analyses")
      assert Enum.any?(filtered["analyses"], &Map.has_key?(&1, "sampled_pair_screen"))

      for {a, b} <- Enum.zip(filtered["analyses"], full["analyses"]) do
        if a["sampled_pair_screen"] do
          assert a["status"] == b["status"]
          assert a["opportunities"] == [] and b["opportunities"] == []
          assert a["evaluated_sample_count"] == 0
        else
          assert a == b
        end
      end
    end
  end
end
