defmodule Orbital.Astro.TrajectoryTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Trajectory, SphericalScene}
  alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
  alias Orbital.Foundation.{CentralBody, Frame}

  test "construction validates the whole grid, including unqueried and cached rows" do
    {:ok, data} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

    scene =
      SphericalScene.new!(
        CentralBody.earth(),
        Frame.earth_inertial_j2000(),
        :utc,
        {CachedEnvironment, data}
      )

    pack = fn times ->
      for t <- times, into: <<>>, do: <<t::float-native, 7000.0::float-native, 0::320>>
    end

    rows = pack.([0, 10, 20])
    assert %Trajectory{} = Trajectory.prepare(scene, rows, 10)
    assert %Trajectory{} = Trajectory.prepare(scene, rows, 10)
    refute Trajectory.prepare(scene, rows, 9)

    for invalid <- [
          pack.([0, 10, 5, 20]),
          pack.([0, 10, 10]),
          pack.([0]),
          rows <> <<0>>,
          rows <> <<30::float-native, 0x7FF8000000000000::native-64, 0::320>>
        ] do
      refute Trajectory.prepare(scene, invalid, 10)
    end
  end
end
