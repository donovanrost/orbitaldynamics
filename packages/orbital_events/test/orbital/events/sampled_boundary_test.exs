defmodule Orbital.Events.SampledBoundaryTest do
  use ExUnit.Case, async: true

  alias Orbital.Events.EventDetectors.{
    AccessWindows,
    Eclipses,
    GroundTrackCrossings,
    TargetVisibility
  }

  alias Orbital.Foundation.{
    CentralBody,
    Ellipsoid,
    Epoch,
    Frame,
    StateVector,
    SurfaceSite,
    Trajectory
  }

  test "explicit linear mode has deterministic split-epoch events for all four detectors" do
    earth = CentralBody.earth()
    body = %{earth | reference_ellipsoid: Ellipsoid.sphere(earth.equatorial_radius_km)}
    radius = body.equatorial_radius_km + 500.0

    states =
      for {t, pos} <- [{0.0, {radius, 0, 0}}, {60.0, {0, radius, 0}}, {120.0, {-radius, 0, 0}}] do
        StateVector.new!(pos, {0, 0, 0}, Epoch.new!(t, :tdb), Frame.earth_inertial_j2000())
      end

    tr = %Trajectory{scenario_id: :historical, states: states, assumptions: %{}}
    site = SurfaceSite.new!(:site, 0.0, 0.0, minimum_elevation_deg: 5.0)

    for {module, opts, expected} <- [
          {Eclipses, [central_body: body, sun_direction: {1.0, 0.0, 0.0}],
           "7d08994112ffb992093469b021b0d43419b1750f42f09badd435f0ebe2cd4a90"},
          {AccessWindows,
           [ground_station: site, central_body: body, earth_orientation: :synthetic],
           "abe32529c747d86f196036bc2141a43446da3db414bfe8c74dd2aff73062fffb"},
          {TargetVisibility, [target: site, central_body: body, earth_orientation: :synthetic],
           "c9b86160baf20bf4d9a7b0fe3eced324b2c5505b63955bc5ce90d1586cc21d21"},
          {GroundTrackCrossings, [crossing: :longitude, longitude_deg: 45.0],
           "1e9e0e64a5f0dd28f899ebfcdb49711b28839158241dad7b8fabaa4c68c1fb13"}
        ] do
      assert {:ok, [_] = events} =
               historical(module, tr, [boundary_refinement: :linear_sample_crossing] ++ opts)

      assert Orbital.Artifact.CanonicalTerm.digest!(events) == expected
    end
  end

  test "fully clipped windows and exact samples retain cadence timing" do
    site = SurfaceSite.new!(:site, 0.0, 0.0, minimum_elevation_deg: 5.0)

    for {module, pos, opts} <- [
          {Eclipses, {-7000, 0, 0}, [sun_direction: {1.0, 0.0, 0.0}]},
          {TargetVisibility, {7000, 0, 0}, [earth_orientation: :synthetic, target: site]},
          {AccessWindows, {7000, 0, 0}, [earth_orientation: :synthetic, ground_station: site]},
          {GroundTrackCrossings, {7000, 0, 0}, [crossing: :latitude, latitude_deg: 0.0]}
        ] do
      states =
        for t <- [0.0, 10.0],
            do:
              StateVector.new!(pos, {0, 0, 0}, Epoch.new!(t, :tdb), Frame.earth_inertial_j2000())

      assert {:ok, [event]} =
               historical(
                 module,
                 %Trajectory{scenario_id: :clipped, states: states, assumptions: %{}},
                 opts
               )

      assert event.metadata.event_timing_policy == :sampled_state_linear_boundary
      assert event.metadata.event_time_tolerance_s == 10.0
      refute Map.has_key?(event.metadata, :root_solver)

      if module != GroundTrackCrossings do
        assert event.metadata.root_refined_boundary_count == 0
        assert event.metadata.boundary_refinement == :clipped_to_sample
      end
    end
  end

  defp historical(Eclipses, tr, opts), do: Eclipses.detect_cylindrical(tr, opts)
  defp historical(mod, tr, opts), do: mod.detect(tr, opts)
end
