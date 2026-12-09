defmodule Orbital.Campaign.Events.ProductsTest do
  use ExUnit.Case, async: true

  alias Orbital.Foundation.{CentralBody, Epoch, Frame, SurfaceSite, StateVector, Trajectory}

  alias Orbital.Events.Events.Products
  alias Orbital.Campaign.AccessEventResultAdmission

  defp trajectory(frame \\ Frame.earth_inertial_j2000()) do
    %Trajectory{
      scenario_id: "source",
      assumptions: %{},
      states:
        for t <- [0, 60, 120] do
          StateVector.new!({7000, 7.5 * t, 0}, {0, 7.5, 0}, Epoch.new!(t, :tai), frame)
        end
    }
  end

  test "study access/visibility products retain accounted timing evidence and survive strict admission" do
    # The inertial x-axis is over eastern longitudes at the J2000 TAI epoch.
    station = SurfaceSite.new!("station", 0, 80)
    target = SurfaceSite.new!("target", 0, 80)

    for {kind, source, result} <- [
          {:ground_station_access, %{ground_station_id: "station"},
           Products.access(trajectory(), ground_station: station)},
          {:target_visibility, %{target_id: "target"},
           Products.visibility(trajectory(), target: target)}
        ] do
      assert {:ok, [event]} = result
      assert event.metadata.event_detector == :shared_event_search
      assert event.metadata.event_search["status"] == "complete_under_search_policy"

      assert event.metadata.event_search["source"]["provenance"]["evaluation"] ==
               "cubic_hermite_sample_interpolant"

      assert event.metadata.validation_level == :analysis

      assert {:ok, [%{events: [_]}], _} =
               AccessEventResultAdmission.admit_event_results([
                 %{scenario_id: "source", event_type: kind, source: source, events: [event]}
               ])
    end
  end

  test "prepared access and visibility share scan and midpoint geometry on a coarse trajectory" do
    alias Orbital.Astro.AccessGeometry
    alias Orbital.Astro.EarthOrientation.Timeline
    alias Orbital.Events.EventDetectors.{AccessWindows, TargetVisibility}

    trajectory = trajectory()
    trajectory = %{trajectory | states: [hd(trajectory.states), List.last(trajectory.states)]}
    {:ok, timeline} = Timeline.for_states(:nominal, trajectory.states)
    samples = Products.surface_samples(trajectory, timeline)
    assert %AccessGeometry.Samples{} = samples
    assert map_size(samples.positions) == 5
    site = SurfaceSite.new!("station", 0, 80)

    for {detector, operation, key} <- [
          {Products, :access, :ground_station},
          {Products, :visibility, :target},
          {AccessWindows, :detect, :ground_station},
          {TargetVisibility, :detect, :target}
        ] do
      opts = [{key, site}, {:central_body, CentralBody.earth()}]

      assert {:ok, expected} =
               apply(detector, operation, [trajectory, [{:earth_orientation, timeline} | opts]])

      assert {:ok, ^expected} =
               apply(detector, operation, [trajectory, [{:earth_orientation, samples} | opts]])
    end

    # A different spacecraft can occupy the same frame and epoch.
    other = %{hd(trajectory.states) | position_km: {-7000, 0, 0}}
    constants = AccessGeometry.site(site, CentralBody.earth())

    assert AccessGeometry.elevation(other, constants, timeline) ==
             AccessGeometry.elevation(other, constants, samples)
  end

  test "invalid frame, body and angular inputs fail before producing event products" do
    station = SurfaceSite.new!("station", 0, 0)
    assert {:error, _} = Products.access(trajectory(Frame.earth_fixed()), ground_station: station)
    body = CentralBody.new!(:other, 1, equatorial_radius_km: 1)
    assert {:error, _} = Products.eclipse(trajectory(), central_body: body)
    assert {:error, _} = Products.crossing(trajectory(), crossing: :latitude, latitude_deg: 100)
    assert {:error, _} = Products.crossing(trajectory(), crossing: :longitude, longitude_deg: 181)
  end

  test "nonisolated coordinate zero remains incomplete instead of becoming an arbitrary crossing" do
    assert {:error, {:incomplete_event_search, report}} =
             Products.crossing(trajectory(), crossing: :latitude, latitude_deg: 0)

    assert report["status"] == "unknown"
  end
end
