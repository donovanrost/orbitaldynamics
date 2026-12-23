defmodule Orbital.MissionReference.Attitude.ReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Vector3}
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.Astro.SphericalScene
  alias Orbital.{Imager.Models.Imaging, Reflector.Models.Illumination}
  alias Orbital.MissionReference.Attitude.Reference
  alias Orbital.Foundation.Quaternion

  defp inputs do
    mission =
      ReferenceMission.load!("priv/studies/reference_attitude.json") |> Map.put("duration_s", 250)

    study =
      ReferenceMission.load!("priv/studies/illumination_attitude.json")

    {mission, study}
  end

  test "diagnostic retention option rejects non-boolean values before preparing a mission" do
    for value <- [nil, "false", 0] do
      assert_raise ArgumentError, ~r/include_samples must be boolean/, fn ->
        Reference.run!(%{}, %{}, include_samples: value)
      end
    end
  end

  test "bound report laws reproduce the guidance grid, joins and AEM nodes" do
    alias Orbital.Attitude.{Profile, Aem}
    {mission, study} = inputs()
    report = Reference.run!(mission, study)
    {p, sources} = Reference.profile!(report, "demo-1")

    for {a, law} <- Enum.zip(report["activities"], Enum.filter(p.segments, &(&1.kind == :law))) do
      profile = %{p | segments: [law]}
      samples = a["attitude_profile"]

      assert {:ok, rows} =
               Profile.reference_many(profile, sources, Enum.map(samples, & &1["epoch_s"]))

      for {k, e} <- Enum.zip(rows, samples) do
        assert Quaternion.distance_deg(k.quaternion, e["quaternion_wxyz"]) < 1.0e-12

        for {v, key} <- [
              {k.angular_velocity_deg_s, "angular_velocity_inertial_deg_s"},
              {k.angular_acceleration_deg_s2, "angular_acceleration_inertial_deg_s2"}
            ] do
          assert Vector3.norm(Vector3.subtract(v, List.to_tuple(e[key]))) < 1.0e-12
        end
      end
    end

    for [a, b] <- Enum.chunk_every(p.segments, 2, 1, :discard) do
      {:ok, x} = Profile.evaluate(%{p | segments: [a]}, sources, a.stop)
      {:ok, y} = Profile.evaluate(%{p | segments: [b]}, sources, b.start)
      assert Quaternion.distance_deg(x.quaternion, y.quaternion) < 1.0e-9

      assert Vector3.norm(Vector3.subtract(x.angular_velocity_deg_s, y.angular_velocity_deg_s)) <
               1.0e-9
    end

    assert {:ok, bytes} =
             Aem.export(p, sources,
               step_s: 1,
               object_id: "1999-001A",
               object_name: "GUIDANCE",
               originator: "TEST",
               creation_date: "2000-001T12:00:00"
             )

    assert {:ok, copy} = Aem.decode(bytes)

    for s <- copy.segments, span <- Tuple.to_list(s.spans), t <- [elem(span, 0), elem(span, 1)] do
      {:ok, x} = Profile.evaluate(p, sources, t)
      {:ok, y} = Profile.evaluate(copy, %{}, t)
      assert Quaternion.distance_deg(x.quaternion, y.quaternion) < 1.0e-9

      assert Vector3.norm(Vector3.subtract(x.angular_velocity_deg_s, y.angular_velocity_deg_s)) <
               1.0e-9
    end
  end

  test "real two-request example reserves acquisition and transitions with reproducible endpoint evidence" do
    {mission, study} = inputs()
    report = Reference.run!(mission, study)
    assert report == Reference.run!(mission, study)
    assert length(report["activities"]) == 2
    [first, second] = report["activities"]
    alias Orbital.MissionAnalysis.Attitude.Plan
    alias Orbital.Attitude.Profile
    frame = Orbital.Foundation.Frame.earth_inertial_j2000()
    profile = Plan.profile!(report, "demo-1", frame, :utc)
    assert Enum.map(profile.segments, & &1.kind) == [:motion, :law, :motion, :law]
    t = first["ends_at_s"] + 0.25
    assert {:ok, midpoint} = Profile.evaluate(profile, %{}, t)
    assert is_tuple(midpoint.quaternion)

    assert_raise ArgumentError, ~r/frame mismatch/, fn ->
      Plan.profile!(report, "demo-1", Orbital.Foundation.Frame.gcrf(), :utc)
    end

    assert first["starts_at_s"] > mission["epoch_s"] + 1
    assert second["starts_at_s"] > first["ends_at_s"]
    [_, transition] = report["attitude_planning"]["transitions"]
    assert transition["required_s"] <= transition["available_s"]
    assert transition["time_margin_s"] >= 0
    assert transition["terminal_orientation_residual_deg"] < 1.0e-8

    for a <- report["activities"] do
      assert Enum.all?(a["endpoint_samples"], & &1["feasible"])
      assert a["attitude_frame"]["name"] == "eci_j2000"

      assert Enum.all?(
               a["attitude_profile"],
               &(&1["rate_deg_s"] <= 2 and &1["accel_deg_s2"] <= 0.2)
             )
    end

    assert report == report |> :json.encode() |> IO.iodata_to_binary() |> :json.decode()
  end

  test "unknown initial state preserves physical opportunities but does not assume acquisition" do
    {mission, study} = inputs()
    study = put_in(study, ["attitude", "assets", "demo-1", "initial"], :null)
    report = Reference.run!(mission, study)
    assert report["activities"] == []
    assert Enum.all?(report["requests"], &(&1["opportunity_count"] > 0))

    assert Enum.all?(
             report["selection_decisions"],
             &(&1["attitude_assessment"]["reason"] == "initial_attitude_unknown")
           )
  end

  test "illumination and imaging provide required full orientations through the same callback" do
    config = %{
      "body_to_payload_quaternion" => [1, 0, 0, 0],
      "roll_reference_inertial" => [0, 0, 1]
    }

    for {name, model} <- [{"illumination", Illumination}, {"imaging", Imaging}] do
      p = ReferenceMission.prepare!(ReferenceMission.load!("priv/studies/reference_#{name}.json"))
      [asset] = p.assets
      [r] = p.requests
      state = Enum.at(asset.trajectory.states, 1)
      {:ok, session, _} = model.prepare(r, asset.capabilities[model], p.context)

      assert {:ok, pose} =
               Orbital.Attitude.Law.resolve(model.pointing_law(session, config), state, session)

      {:ok, scene} = SphericalScene.at(p.context, state, r.subject)

      expected =
        if model == Illumination, do: Illumination.normal(scene), else: scene.target_direction

      y = Orbital.Foundation.Arguments.unit!(Vector3.cross(expected, {0, 0, 1}), "cross axis")
      x = Vector3.cross(y, expected)
      independent = Quaternion.from_axes(x, y, expected)
      assert Quaternion.distance_deg(pose.quaternion, independent) < 1.0e-12

      assert Vector3.norm(
               Vector3.subtract(Quaternion.rotate(pose.quaternion, {0, 0, 1}), expected)
             ) < 1.0e-12
    end
  end

  test "a common off-axis pose misses camera and mirror, and contradictory mirror mounts fail" do
    alias Orbital.Reflector.Path.Checks.ReflectedBeam

    config = %{
      "body_to_payload_quaternion" => [1, 0, 0, 0],
      "roll_reference_inertial" => [0, 0, 1]
    }

    assert_raise ArgumentError, ~r/mirror normal/, fn ->
      ReflectedBeam.validate_mount!(%{"mirror_normal_body" => [1, 0, 0]}, %{
        Illumination => config
      })
    end

    assert :ok =
             ReflectedBeam.validate_mount!(%{"mirror_normal_body" => [0, 0, 1]}, %{
               Illumination => config
             })

    for {name, model} <- [{"imaging", Imaging}, {"illumination", Illumination}] do
      p = ReferenceMission.prepare!(ReferenceMission.load!("priv/studies/reference_#{name}.json"))
      [asset] = p.assets
      [r] = p.requests
      [prior, state | _] = asset.trajectory.states
      {:ok, s, _} = model.prepare(r, asset.capabilities[model], p.context)
      {:ok, k} = Orbital.Attitude.Law.resolve(model.pointing_law(s, config), state, s)

      pose =
        Map.merge(config, %{
          "quaternion_wxyz" => [1, 0, 0, 0],
          "target_inertial" => Tuple.to_list(k.target),
          "sun_inertial" => Tuple.to_list(k.sun)
        })

      {:ok, row} = model.evaluate_attitude(state, prior, s, pose)
      refute hd(row.checks)["passed"]

      {:ok, row} =
        model.evaluate_attitude(
          state,
          prior,
          s,
          Map.put(pose, "quaternion_wxyz", Tuple.to_list(k.quaternion))
        )

      assert hd(row.checks)["passed"]
    end
  end
end
