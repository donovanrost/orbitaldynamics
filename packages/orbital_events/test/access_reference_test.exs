defmodule Orbital.Events.AccessReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.Events.EventDetectors.{AccessWindows, TargetVisibility}
  alias Orbital.Events.Events.Products
  alias Orbital.Foundation.{Epoch, Frame, StateVector, SurfaceSite, Trajectory}

  defp arc do
    states =
      for t <- -600..600//60 do
        a = t * 0.0011
        c = :math.cos(a)
        s = :math.sin(a)

        StateVector.new!(
          {7000 * c, 7000 * s, 0},
          {-7.7 * s, 7.7 * c, 0},
          Epoch.new!(t),
          Frame.earth_inertial_j2000()
        )
      end

    %Trajectory{scenario_id: :pass, states: states, assumptions: %{}}
  end

  test "equatorial pass on the product grid and the detector anchors" do
    tr = arc()
    site = SurfaceSite.new!(:equator, 0, 0, minimum_elevation_deg: 5)
    station = [ground_station: site, earth_orientation: :synthetic]
    target = [target: site, earth_orientation: :synthetic]
    product = Products.access(tr, station)

    assert [^product, ^product] =
             Products.access_many(tr, [site, site], earth_orientation: :synthetic)

    results = [
      product,
      Products.visibility(tr, target),
      AccessWindows.detect(tr, station),
      TargetVisibility.detect(tr, target),
      AccessWindows.detect(tr, [{:boundary_refinement, :bracketed_bisection} | station]),
      TargetVisibility.detect(tr, [{:boundary_refinement, :linear_sample_crossing} | target])
    ]

    frozen = [
      {336.6554260253906, "refined_event"},
      {336.6554260253906, "refined_event"},
      {336.6550264667284, :root_refined},
      {336.6550264667284, :root_refined},
      {336.65496826171875, :root_refined},
      {338.07288958241935, :interpolated}
    ]

    for {result, {half_span, kind}} <- Enum.zip(results, frozen) do
      assert {:ok, [event]} = result
      assert_in_delta Epoch.to_seconds(event.starts_at), -half_span, 1.0e-9
      assert_in_delta Epoch.to_seconds(event.ends_at), half_span, 1.0e-9
      assert event.metadata.sample_count == 11
      assert event.metadata.start_boundary == kind
      assert event.metadata.end_boundary == kind
    end

    assert {:error, {:incomplete_event_search, _}} =
             Products.access(tr, [{:root_max_iterations, 1} | station])

    assert {:error, {:boundary_refinement_failed, :start, {:root_refinement_not_converged, _}}} =
             AccessWindows.detect(tr, [{:root_max_iterations, 1} | station])

    assert {:error, {:root_refinement_not_converged, _}} =
             TargetVisibility.detect(tr, [{:root_max_iterations, 1} | target])
  end
end
