defmodule Orbital.MissionReference.LunarFixture do
  @moduledoc false
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.Epoch
  alias Orbital.MissionReference.ReferenceResolution.RefinedScreen
  @start 820_500_000.0
  def attach(c) do
    alias Orbital.Astro.Environment.Ephemeris

    path =
      Path.expand("../../../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp", __DIR__)

    {:ok, kernel} = Ephemeris.load(path)

    {:ok, h} =
      Ephemeris.prepare(
        kernel,
        :moon,
        :earth,
        {Epoch.new!(@start, :utc), Epoch.new!(@start + 300, :utc)},
        axes: :eci_j2000
      )

    scene = SphericalScene.with_moon!(c.scene, h)
    {sample, _, lookup} = RefinedScreen.build!([c.asset], 30, scene, true)
    %{c | scene: scene, sample: sample, lookup: lookup}
  end
end
