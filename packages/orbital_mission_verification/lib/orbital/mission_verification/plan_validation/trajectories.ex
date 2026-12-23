defmodule Orbital.MissionVerification.PlanValidation.Trajectories do
  @moduledoc false
  alias Orbital.MissionVerification.PlanValidation.Checker, as: C

  def snapshot(inputs, report, label) do
    m = inputs["mission"]

    expected =
      for asset <- m["assets"],
          Map.has_key?(asset, "propagator"),
          asset["propagator"] != %{"kind" => "j2"},
          into: %{},
          do: {asset["id"], asset}

    saved = Map.get(report, "trajectory_providers", %{})

    identity =
      if map_size(saved) > 0 do
        C.digest(%{
          "mission_sha256" => C.digest(m),
          "study_sha256" => C.digest(inputs["study"]),
          "trajectory_providers" => saved
        })
      end

    valid =
      report["trajectory_identity_sha256"] === identity and
        Enum.sort(Map.keys(expected)) == Enum.sort(Map.keys(saved)) and
        (map_size(saved) == 0 or is_nil(inputs["study"]["rolling_horizon"])) and
        grid_matches?(saved, report) and
        Enum.all?(expected, fn {id, asset} -> matches?(asset, saved[id], m) end) and
        Enum.all?(report["analyses"] || [], fn row ->
          get_in(row, ~w(trajectory_assumptions trajectory_provider)) === saved[row["asset_id"]]
        end)

    C.check(
      valid,
      "trajectory_provider",
      label,
      "provider, source, grid or row evidence differs from the declared trajectory"
    )
  rescue
    _ -> [C.issue("trajectory_provider", label, "invalid trajectory evidence")]
  end

  defp grid_matches?(saved, _) when map_size(saved) == 0, do: true

  defp grid_matches?(saved, report) do
    step = report["integration_anchor_step_s"]
    replay = report["evidence_replay"]

    (is_nil(replay) or get_in(replay, ~w(options anchor_step_s)) == step) and
      Enum.all?(report["analyses"] || [], fn row ->
        get_in(row, ~w(trajectory_assumptions integration_anchor_step_s)) == step
      end) and
      Enum.all?(saved, fn {_, e} -> e["anchor_step_s"] == step end)
  end

  defp matches?(asset, e, m) do
    spec = asset["propagator"]
    p = e["parameters"]
    step = e["anchor_step_s"]

    e["kind"] == spec["kind"] and e["version"] == 1 and e["recipe_sha256"] == C.digest(spec) and
      e["reconstruction"] == "cubic_hermite_pv" and e["origin"] == "earth" and
      e["frame"] == "eci_j2000" and e["time_scale"] == "utc" and
      e["epoch_s"] == m["epoch_s"] and e["duration_s"] == m["duration_s"] and is_number(step) and
      step > 0 and
      e["anchor_count"] == count(m["duration_s"], step) and
      is_number(e["acceleration_bound_km_s2"]) and e["acceleration_bound_km_s2"] > 0 and
      Regex.match?(~r/\A[0-9a-f]{64}\z/, e["rows_sha256"]) and
      residual?(spec, e, "position", "m", 1.0) and residual?(spec, e, "velocity", "m_s", 0.1) and
      source_matches?(spec, p) and
      case spec["kind"] do
        "numerical" ->
          p["integrator"] == "dop853" and p["gravity"] == spec["gravity"] and
            p["drag"] == spec["drag"] and
            p["mass_kg"] == asset["dry_mass_kg"] and
            p["gm_source"] == if(spec["third_body"], do: "gm_de440.tpc") and
            p["third_body"] == third_body(spec["third_body"])

        "sgp4" ->
          p["format"] == spec["format"] and p["source_sha256"] == digest(spec["source"])

        "ephemeris" ->
          p["source_sha256"] == digest(spec["source"])

        _ ->
          false
      end
  end

  defp source_matches?(%{"origin" => "moon"} = spec, p) do
    {bytes, frame} =
      case spec["kind"] do
        "numerical" ->
          {spec["third_body"]["spk_base64"], "moon_eme2000"}

        "ephemeris" ->
          {spec["spk_base64"],
           Map.fetch!(%{"ICRF" => "moon_icrf", "EME2000" => "moon_eme2000"}, p["frame"])}
      end

    p["source_center"] == "moon" and p["source_frame"] == frame and
      p["translation_spk_sha256"] == digest(Base.decode64!(bytes))
  end

  defp source_matches?(spec, p),
    do:
      Map.get(spec, "origin", "earth") == "earth" and
        not Enum.any?(~w(source_center source_frame translation_spk_sha256), &Map.has_key?(p, &1))

  defp count(duration, step) do
    n = floor(duration / step)
    if abs(n * step - duration) <= 1.0e-12, do: n + 1, else: n + 2
  end

  defp third_body(%{"spk_base64" => bytes}), do: %{"spk_sha256" => digest(Base.decode64!(bytes))}
  defp third_body(other), do: other
  defp digest(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  defp residual?(spec, e, name, unit, default) do
    key = name <> "_tolerance_" <> unit
    limit = Map.get(spec, key, default)
    value = e["max_" <> name <> "_residual_" <> unit]

    is_number(limit) and limit > 0 and limit == e[key] and is_number(value) and value >= 0 and
      value <= limit
  end
end
