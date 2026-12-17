defmodule Orbital.MissionReference.LunarFixture do
  @moduledoc false
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.Epoch
  alias Orbital.MissionReference.ReferenceResolution.RefinedScreen

  def handle(start, stop) do
    alias Orbital.Astro.Environment.Ephemeris

    path =
      Path.expand("../../../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp", __DIR__)

    {:ok, kernel} = Ephemeris.load(path)

    {:ok, h} =
      Ephemeris.prepare(
        kernel,
        :moon,
        :earth,
        {Epoch.new!(start, :utc), Epoch.new!(stop, :utc)},
        axes: :eci_j2000
      )

    h
  end

  def attach(c) do
    states = c.asset.trajectory.states
    h = handle(hd(states).epoch.seconds_since_j2000, List.last(states).epoch.seconds_since_j2000)
    scene = SphericalScene.with_moon!(c.scene, h)
    {sample, _, lookup} = RefinedScreen.build!([c.asset], 30, scene, true)
    %{c | scene: scene, sample: sample, lookup: lookup}
  end
end
