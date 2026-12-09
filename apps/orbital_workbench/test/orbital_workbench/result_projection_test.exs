defmodule OrbitalWorkbench.ResultProjectionTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{FrameTransform, SphericalScene}
  alias Orbital.Astro.Environment.{SourceBoundProvider, CachedEnvironment}
  alias Orbital.Foundation.{Epoch, Frame, CentralBody, StateVector}

  test "reported track coordinates match the ITRF position" do
    {:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
    {:ok, timeline} = SourceBoundProvider.timeline(dataset)
    body = CentralBody.earth()
    frame = Frame.earth_inertial_j2000()
    context = SphericalScene.new!(body, frame, :utc, {CachedEnvironment, dataset})

    state =
      StateVector.new!({-1500, 6800, 1200}, {-7, -1, 0}, Epoch.new!(820_550_849.5, :utc), frame)

    [%{"points" => [point]}] =
      OrbitalWorkbench.ResultProjection.tracks(%{
        context: context,
        assets: [%{id: "demo", trajectory: %{states: [state]}}]
      })

    {:ok, %{state: fixed}} = FrameTransform.transform(state, Frame.itrf(), body, timeline)
    {x, y, z} = fixed.position_km

    {latitude, _, _} =
      Orbital.Foundation.Ellipsoid.from_cartesian(CentralBody.surface(body), {x, y, z})

    assert_in_delta point["lat"], latitude, 1.0e-9

    assert_in_delta point["lon"], SphericalScene.degrees(:math.atan2(y, x)), 1.0e-9
  end
end
