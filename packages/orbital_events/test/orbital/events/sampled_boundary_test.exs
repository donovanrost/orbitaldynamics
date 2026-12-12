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

  test "explicit linear mode reproduces the historical event bytes for all four detectors" do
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
           "d7c0e84c5748e5026bb40ec7082346eb7272aa29912606d004a4f471bf45cc9a"},
          {AccessWindows,
           [ground_station: site, central_body: body, earth_orientation: :synthetic],
           "f139a3a4512c4dec6ba86398720bf408c2414ee9e73baae9df6ea856afbbde52"},
          {TargetVisibility, [target: site, central_body: body, earth_orientation: :synthetic],
           "14842951de64d1495573bad4ee04d4cc5ed3310ccf0f18611c1142f8dc021343"},
          {GroundTrackCrossings, [crossing: :longitude, longitude_deg: 45.0],
           "7c9719c184c42dca7760767f7e1f6770622beff9c5c01c43682291cdc206060b"}
        ] do
      assert {:ok, [_] = events} =
               historical(module, tr, [boundary_refinement: :linear_sample_crossing] ++ opts)

      bytes = :erlang.term_to_binary(events, [:deterministic])
      assert Base.encode16(:crypto.hash(:sha256, bytes), case: :lower) == expected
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
