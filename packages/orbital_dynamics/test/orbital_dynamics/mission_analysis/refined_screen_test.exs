defmodule OrbitalDynamics.MissionAnalysis.RefinedScreenTest do
  use ExUnit.Case, async: true
  alias OrbitalDynamics.Vector3

  alias OrbitalDynamics.MissionAnalysis.{
    ReferenceMission,
    RefinedScreen,
    SphericalScene,
    ConstellationScaling
  }

  alias OrbitalDynamics.MissionAnalysis.Attitude.Reference

  defp unit(v), do: Vector3.scale(v, 1 / Vector3.norm(v))

  defp cross_track_target(up, request, start) do
    {x, y, z} = up

    target = %{
      request.subject
      | latitude_deg: :math.asin(z) * 180 / :math.pi(),
        longitude_deg: :math.atan2(y, x) * 180 / :math.pi()
    }

    %{request | subject: target, starts_at_s: start, ends_at_s: start + 30}
  end

  test "a grazing pass between two below-horizon anchors survives" do
    base = ReferenceMission.load!("studies/reference_illumination.json")

    p =
      ReferenceMission.prepare!(%{
        base
        | "duration_s" => 30,
          "sample_step_s" => 30,
          "max_step_s" => 30
      })

    [asset] = p.assets
    [request] = p.requests
    {sample, screen} = RefinedScreen.build!(p.assets, 30, p.context)
    t = hd(asset.trajectory.states).epoch.seconds_since_j2000

    [a, m, b] =
      for dt <- [0, 15, 30] do
        {:ok, state} = sample.(asset, t + dt)
        {:ok, env} = SphericalScene.environment_at(p.context, state)
        {x, y, z} = state.position_km
        c = :math.cos(env.rotation_angle_rad)
        s = :math.sin(env.rotation_angle_rad)
        {c * x + s * y, -s * x + c * y, z}
      end

    tangent = unit(Vector3.subtract(b, a))
    radial = Vector3.subtract(m, Vector3.scale(tangent, Vector3.dot(m, tangent)))
    radius = p.context.body.equatorial_radius_km
    fraction = (radius + 0.05) / Vector3.norm(radial)
    side = unit(Vector3.cross(tangent, radial))

    up =
      Vector3.add(
        Vector3.scale(unit(radial), fraction),
        Vector3.scale(side, :math.sqrt(1 - fraction * fraction))
      )

    assert Vector3.dot(a, up) < radius and Vector3.dot(b, up) < radius
    assert Vector3.dot(m, up) > radius
    graze = cross_track_target(up, request, t)
    session = %{scene: p.context}
    assert RefinedScreen.exclusion(screen, sample, asset, session, graze) == nil
    far = cross_track_target(Vector3.scale(up, -1), request, t)
    policy = %{reference_screen: screen, state_at: sample}
    assert RefinedScreen.within_budget?([asset], [far], p.context, policy, 0)
    refute RefinedScreen.within_budget?([asset], [graze], p.context, policy, 0)

    assert RefinedScreen.exclusion(screen, sample, asset, session, far)[
             "upper_horizon_numerator_km"
           ] < 0

    assert RefinedScreen.exclusion(screen, fn a, t -> sample.(a, t) end, asset, session, far) ==
             nil

    assert RefinedScreen.exclusion(
             screen,
             sample,
             asset,
             %{scene: %{p.context | time_scale: :tai}},
             far
           ) == nil
  end

  test "uncertified RK4 stages fall back and cannot reduce the work charged at admission" do
    base = ReferenceMission.load!("studies/reference_illumination.json")

    p =
      ReferenceMission.prepare!(%{
        base
        | "duration_s" => 30,
          "sample_step_s" => 30,
          "max_step_s" => 30
      })

    [asset] = p.assets
    [a, b] = asset.trajectory.states
    fast = %{a | velocity_km_s: {10000, 0, 0}}
    asset = %{asset | trajectory: %{asset.trajectory | states: [fast, b]}}
    {sample, screen} = RefinedScreen.build!([asset], 30, p.context)
    [request] = p.requests

    request = %{
      request
      | starts_at_s: a.epoch.seconds_since_j2000,
        ends_at_s: b.epoch.seconds_since_j2000
    }

    assert RefinedScreen.exclusion(screen, sample, asset, %{scene: p.context}, request) == nil
    policy = %{reference_screen: screen, state_at: sample}
    refute RefinedScreen.within_budget?([asset], [request], p.context, policy, 1)
    assert RefinedScreen.within_budget?([asset], [request], p.context, policy, 2)
  end

  @tag :integration
  test "final Sun reuse preserves all physical samples, including different angle limits" do
    {m, s} = ConstellationScaling.distinct_inputs!(6)

    s =
      update_in(s, ["path_constraints", "assets", "demo-2", "rules"], fn rules ->
        Enum.map(rules, fn rule ->
          if rule["id"] == "sun_axis",
            do: put_in(rule, ["configuration", "minimum_angle_deg"], 110),
            else: rule
        end)
      end)

    opts = [include_samples: false, refined_screen: true]
    original = Reference.run!(m, s, opts)
    changed = put_in(s, ["path_constraints", "reuse_sun_checks"], true)
    reused = Reference.run!(m, changed, opts)

    for k <- ~w(requests activities opportunities selection_decisions remaining_resource_budgets),
        do: assert(original[k] == reused[k])

    before = original["attitude_planning"]
    after_reuse = reused["attitude_planning"]
    assert Map.delete(before, "path_constraints") == Map.delete(after_reuse, "path_constraints")

    assert before["path_constraints"]["captured_rules"] ==
             after_reuse["path_constraints"]["captured_rules"]

    budget = after_reuse["path_constraints"]["rule_evaluation_count"]
    assert budget < before["path_constraints"]["rule_evaluation_count"]

    assert {:error, :path_evaluation_budget_exhausted} =
             Reference.run_profiled(
               m,
               put_in(s, ["path_constraints", "max_evaluations"], budget),
               opts
             )

    assert {:ok, _, _} =
             Reference.run_profiled(
               m,
               put_in(changed, ["path_constraints", "max_evaluations"], budget),
               opts
             )
  end

  @tag :integration
  test "exhaustive and screened refined windows, decisions and complete physical replay agree" do
    {m, s} = ConstellationScaling.distinct_inputs!(6)
    first = Reference.run!(m, s, include_samples: false)
    second = Reference.run!(m, s, include_samples: false, refined_screen: true)

    for k <-
          ~w(opportunities activities selection_decisions remaining_resource_budgets attitude_planning),
        do: assert(first[k] == second[k])

    assert first["opportunities"] != []

    assert Enum.any?(
             second["analyses"],
             &get_in(&1, ["opportunity_evidence", "refined_visibility_bound"])
           )

    for {a, b} <- Enum.zip(first["analyses"], second["analyses"]) do
      if get_in(b, ["opportunity_evidence", "refined_visibility_bound"]) do
        assert a["opportunities"] == [] and b["opportunities"] == []
      else
        assert a == b
      end
    end
  end
end
