defmodule Orbital.OrbitData.PackedOemTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Trajectory.Provider
  alias Orbital.Foundation.Epoch
  alias Orbital.OrbitData
  alias Orbital.OrbitData.TrajectoryProvider

  @header """
  CCSDS_OEM_VERS = 3.0
  CREATION_DATE = 2024-01-01T00:00:00Z
  ORIGINATOR = TEST
  META_START
  OBJECT_NAME = TEST
  OBJECT_ID = A
  CENTER_NAME = EARTH
  REF_FRAME = EME2000
  TIME_SYSTEM = UTC
  START_TIME = 2000-01-01T12:00:00
  STOP_TIME = 2000-01-01T13:00:00
  INTERPOLATION = HERMITE
  INTERPOLATION_DEGREE = 3
  META_STOP
  """

  defp source do
    @header <>
      Enum.map_join(0..1025, fn i ->
        tag = Orbital.Ccsds.Epoch.format(Epoch.new!(i, :utc))
        "#{tag} 7000 #{i} 0 0 1 0\n"
      end)
  end

  defp interpolate(text, t) do
    OrbitData.import_ccsds_oem(text,
      interpolate: true,
      strategy_epoch: Epoch.new!(t, :utc),
      source_revision: "fixture",
      max_bracket_s: 2.0
    )
  end

  test "Hermite selection crosses a batch boundary and reuses a bracket for subdivisions" do
    text = source()
    ctx = %{epoch: Epoch.new!(1023, :utc), duration: 2, step: 0.25}
    times = [0, 0.25, 0.5, 1, 1.25, 2]
    assert {:ok, states, _} = TrajectoryProvider.evaluate(%{"source" => text}, ctx, times)
    assert Enum.map(states, &elem(&1.position_km, 1)) == Enum.map(times, &(&1 + 1023))
    assert {:ok, _} = interpolate(text, 1023.5)
    assert {:ok, _} = OrbitData.import_ccsds_oem(text, sample: :last)
  end

  test "a bad label outside the requested bracket still fails validation" do
    text = source() <> "2000-01-01T12:17:06.0000000000000001 7000 1026 0 0 1 0\n"
    ctx = %{epoch: Epoch.new!(0, :utc), duration: 1, step: 1}

    e =
      assert_raise Provider.Error, fn ->
        TrajectoryProvider.evaluate(%{"source" => text}, ctx, [0, 1])
      end

    assert e.reason == :excess_epoch_precision
    assert {:error, {:invalid_field, "ephemeris_data.epoch"}} = interpolate(text, 0.5)
  end
end
