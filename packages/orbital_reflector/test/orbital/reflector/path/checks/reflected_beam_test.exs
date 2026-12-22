defmodule Orbital.Reflector.Path.Checks.ReflectedBeamTest do
  use ExUnit.Case, async: true
  alias Orbital.{MissionAnalysis.Path.Check, Reflector.Path.Checks.ReflectedBeam}

  test "central hit coordinates agree with an independent ITRF transform" do
    alias Orbital.Astro.{FrameTransform, SphericalScene}
    alias Orbital.Astro.Environment.{SourceBoundProvider, CachedEnvironment}
    alias Orbital.Foundation.{Epoch, Frame, StateVector, CentralBody, Pointing, Vector3}
    {:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
    {:ok, timeline} = SourceBoundProvider.timeline(dataset)
    body = CentralBody.earth()
    frame = Frame.earth_inertial_j2000()
    scene = SphericalScene.new!(body, frame, :utc, {CachedEnvironment, dataset})
    state = StateVector.new!({7000, 0, 0}, {0, 0, 0}, Epoch.new!(820_550_849.5, :utc), frame)
    {:ok, env} = SphericalScene.environment_at(scene, state)
    state = %{state | position_km: Vector3.scale(env.sun_direction, 7000)}
    normal = Vector3.cross(env.sun_direction, {0, 0, 1})

    config = %{
      "mirror_normal_body" => Tuple.to_list(normal),
      "back_face_behavior" => "two_sided_reflecting_by_assumption",
      "solar_angular_radius_deg" => 0.25,
      "beam_padding_deg" => 0,
      "exclusion_regions" => []
    }

    {:ok, options, _} = ReflectedBeam.prepare(nil, scene, config)
    mode = %{"parameters" => %{"optical_behavior" => "reflecting"}}

    {:ok, result} =
      ReflectedBeam.evaluate(state, Pointing.new!(frame, {1, 0, 0, 0}), mode, options)

    {:ok, %{state: fixed}} = FrameTransform.transform(state, Frame.itrf(), body, timeline)
    {x, y, z} = fixed.position_km
    hit = result.metrics["central_ray_hit"]

    assert_in_delta hit["latitude_deg"],
                    SphericalScene.degrees(
                      :math.atan2(
                        z,
                        :math.sqrt(x * x + y * y) * :math.pow(1 - body.reference_ellipsoid.f, 2)
                      )
                    ),
                    1.0e-9

    assert_in_delta hit["longitude_deg"], SphericalScene.degrees(:math.atan2(y, x)), 1.0e-9
  end

  test "contributes an empty beam-proof table when there is no refinement" do
    assert Check.interval_proofs(ReflectedBeam, %{}, %{id: "a"}, %{}, %{}) ==
             [{"beam_interval_proofs", "beam_interval_proof_index", []}]
  end

  test "interval proofs only apply to a reflecting mode" do
    assert ReflectedBeam.interval_proof_applies?(%{
             "parameters" => %{"optical_behavior" => "reflecting"}
           })

    refute ReflectedBeam.interval_proof_applies?(%{
             "parameters" => %{"optical_behavior" => "absorbing"}
           })
  end
end
