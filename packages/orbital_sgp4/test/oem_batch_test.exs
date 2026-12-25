defmodule Orbital.Sgp4.OemBatchTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation.Parameters, FrameTransform}
  alias Orbital.Foundation.{Frame, Epoch}
  alias Orbital.OrbitData.{Catalog, Ephemeris}
  alias Orbital.Sgp4.Batch

  @tle File.read!(Path.expand("../../orbital_orbit_data/priv/catalog/alpha.tle", __DIR__))
  defp time(x), do: Epoch.add(Epoch.new!(757_382_400, :utc), x)
  defp tag(x), do: Orbital.Ccsds.Epoch.format(time(x))

  defp source(frame, method, d) do
    """
    CCSDS_OEM_VERS = 3.0
    CREATION_DATE = #{tag(0)}
    ORIGINATOR = TEST
    META_START
    OBJECT_NAME = TEST
    OBJECT_ID = 2020-001A
    CENTER_NAME = EARTH
    REF_FRAME = #{frame}
    TIME_SYSTEM = UTC
    START_TIME = #{tag(0)}
    STOP_TIME = #{tag(1030)}
    INTERPOLATION = #{method}
    INTERPOLATION_DEGREE = #{d}
    META_STOP
    """ <>
      Enum.map_join(0..1030, fn i ->
        "#{tag(i)} #{7000 + :math.sin(i)} #{i} 1 #{:math.cos(i)} 1 0" <>
          if(rem(i, 2) == 0, do: " 1 2 3\n", else: "\n")
      end)
  end

  test "mixed tile matches scalar PV and kinematic rotation across history batches" do
    {:ok, p} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))
    :rand.seed(:exsss, {1, 2, 3})

    times =
      [0, 1023.5, 1030, 1023.5, 1024, 0.01, 1029.8] ++
        Enum.map(1..8, fn _ -> :rand.uniform() * 1030 end)

    epochs = Enum.map(times, &time/1)

    gp = [
      {"a", @tle, %{format: :tle, namespace: "GP"}},
      {"z", @tle, %{format: :tle, namespace: "OTHER"}}
    ]

    {:ok, base} = Catalog.ingest(gp, source: "test")

    for {frame, m, d} <- [
          {"GCRF", "HERMITE", 7},
          {"ITRF", "LAGRANGE", 7},
          {"TEME", "LINEAR", 1},
          {"EME2000", "HERMITE", 5}
        ] do
      {:ok, s} =
        Catalog.ingest([{"b", source(frame, m, d), %{format: :oem, namespace: "OWNER"}} | gp],
          source: "test"
        )

      block = Catalog.elements(s)
      {:ephemeris, e} = Catalog.entry(s, 1).orbit
      {:ok, plain} = Batch.grid(epochs)
      assert {:error, :missing_ephemeris_grid} = Batch.propagate_catalog(block, 0..2, plain)

      for target <- [Frame.teme(), Frame.gcrf()] do
        {:ok, g} = Batch.grid(epochs, frame: target, policy: p, catalog: block)
        {:ok, expected} = Batch.propagate_catalog(Catalog.elements(base), 0..1, g)
        {:ok, tile} = Batch.propagate_catalog(block, 0..2, g)
        size = length(times) * 48
        <<a::binary-size(^size), b::binary-size(^size), c::binary>> = tile.states
        assert a <> c == expected.states
        assert tile.status == :binary.copy(<<0>>, 3 * length(times))

        assert {:ok, %{states: ^b}} =
                 Batch.propagate_catalog(Catalog.Elements.slice(block, 1..1), 0..0, g)

        for {epoch, j} <- Enum.with_index(epochs) do
          {:ok, r} = Ephemeris.evaluate(e, epoch)

          {x, v} =
            if r.frame == target do
              {r.position_km, r.velocity_km_s}
            else
              {:ok, rot} = FrameTransform.prepare(r.frame, target, epoch, p)
              FrameTransform.apply(rot, r.position_km, r.velocity_km_s)
            end

          values = for <<y::little-float-64 <- binary_part(b, j * 48, 48)>>, do: y

          for {y, z} <- Enum.zip(values, Tuple.to_list(x) ++ Tuple.to_list(v)),
              do: assert_in_delta(y, z, 1.0e-10 + abs(z) * 1.0e-12)
        end
      end
    end
  end
end
