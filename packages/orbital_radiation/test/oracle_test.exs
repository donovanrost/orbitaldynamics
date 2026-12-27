defmodule Orbital.Radiation.OracleTest do
  use ExUnit.Case, async: true
  alias Orbital.Radiation.{Orbit, TrappedFlux, Regions, Spectrum}
  @moduletag :integration
  @models [:ae8min, :ae8max, :ap8min, :ap8max]
  files = ~w(ae8min.asc ae8max.asc ap8min.asc ap8max.asc gsfc66.dat jensen_cain_62.dat)

  unless System.get_env("RADIATION_DATA") &&
           Enum.all?(files, &File.regular?(Path.join(System.fetch_env!("RADIATION_DATA"), &1))) do
    @moduletag skip: "Set RADIATION_DATA to the directory with the six ModelWeb files"
  end

  test "inertial proton search matches all six shared-timeline windows and peaks" do
    alias Orbital.Astro.EarthOrientation.{Parameters, Timeline}
    source = Orbit.source(:leo, 1, Orbital.Foundation.Frame.gcrf())
    {:ok, fixed} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))
    {:ok, timeline} = Timeline.prepare(fixed, source.start, source.stop)
    model = Orbit.model(:ap8min)

    search = fn policy ->
      q = Regions.quantity(model, :integral, energy_mev: 10, earth_orientation: policy)
      Regions.crossings(source, q, 130, Orbit.controls(source))
    end

    assert {:ok, result} = search.(fixed)
    assert length(result.windows) == 6
    assert search.(timeline) === {:ok, result}
  end

  defp rows(file) do
    Path.join([__DIR__, "fixtures", file])
    |> File.stream!()
    |> Enum.map(fn line ->
      Enum.map(String.split(line), fn word ->
        {v, ""} = Float.parse(word)
        v
      end)
    end)
  end

  defp compare(value, status, expected) when expected < -1.0e20 do
    assert status != :valid
    assert value == 0
  end

  defp compare(value, status, expected) do
    assert status == :valid
    assert_in_delta value, expected, max(1.0e-7, abs(expected) * 1.0e-5)
  end

  test "IRBEM get_AE8_AP8_flux, integral and central differential" do
    for name <- @models do
      model = Orbit.model(name)
      electron = name in [:ae8min, :ae8max]

      energies =
        if electron,
          do: [0.05, 0.1, 0.23, 0.5, 1, 2.3, 5, 6.9],
          else: [0.2, 0.6, 1, 4.5, 10, 20, 60, 180]

      data = rows("#{name}.ref")
      s = TrappedFlux.lookup(model, Enum.map(data, fn [b, l | _] -> {l, b} end), energies)

      for {[_, l, k, i, d], index} <- Enum.with_index(data) do
        cell = Spectrum.cell(s, index, trunc(k))
        # The wrapper's lower bound is a promoted single-precision literal.
        if electron and l < 1.2000000476837158 do
          assert i < -1.0e20 and d < -1.0e20
        else
          compare(cell.integral, cell.integral_status, i)
          compare(cell.differential, cell.differential_status, d)
        end
      end
    end
  end

  test "historical vector field, magnetic minimum and McIlwain L" do
    for name <- [:ae8min, :ap8max] do
      data = rows("#{name}.vec")
      points = for [x, y, z | _] <- data, do: {x * 6371.2, y * 6371.2, z * 6371.2}
      s = TrappedFlux.magnetic_coordinates(Orbit.model(name), points)

      for {[_, _, _, x, y, z, l, min], i} <- Enum.with_index(data) do
        c = Spectrum.coordinates(s, i)
        {a, b, d} = c.vector_nt
        assert :math.sqrt((x - a) ** 2 + (y - b) ** 2 + (z - d) ** 2) < c.b_nt * 1.0e-6
        assert_in_delta c.l, abs(l), abs(l) * 1.0e-6
        assert_in_delta c.b_min_nt, min, min * 1.0e-6
      end
    end
  end

  test "fly_in_nasa_aeap1 on low and transfer orbits" do
    for {kind, step} <- [leo: 600, gto: 360], {name, j} <- Enum.with_index(@models) do
      s =
        TrappedFlux.sample(
          Orbit.model(name),
          Orbit.source(kind),
          if(j < 2, do: [0.1, 1], else: [1, 10]),
          step_s: step
        )

      for {values, i} <- Enum.with_index(rows("#{kind}.ref")), k <- 0..1 do
        c = Spectrum.cell(s, i, k)
        l = Spectrum.coordinates(s, i).l

        if j >= 2 or l >= 1.2000000476837158 do
          expected = Enum.at(values, 2 * j + k)
          ratio = Spectrum.coordinates(s, i).b_over_b0
          # A sub-ppm field residual can move a point across a TRARA bin.
          # Accept the neighboring bin only if the input straddles that boundary.
          if expected > 0 and abs(c.integral / expected - 1) > 1.0e-5 do
            scale = if j < 2, do: 1024, else: 2048
            assert abs(ratio * scale - round(ratio * scale)) < 0.001

            neighbor =
              TrappedFlux.lookup(
                Orbit.model(name),
                [{l, ratio - 1.0e-6}, {l, ratio + 1.0e-6}],
                s.energies_mev
              )

            assert Enum.any?([0, 1], fn n ->
                     abs(Spectrum.cell(neighbor, n, k).integral / expected - 1) < 1.0e-5
                   end)

            assert abs(:math.log10(c.integral / expected)) < 0.02
          else
            compare(c.integral, c.integral_status, expected)
          end
        end
      end
    end
  end

  test "AP8MIN SAA boundaries against the one-second IRBEM scan" do
    q = Regions.quantity(Orbit.model(:ap8min), :integral, energy_mev: 10)
    s = Orbit.source(:leo)

    {:ok, %{windows: windows}} = Regions.crossings(s, q, 130, Orbit.controls(s))
    # The first sample on the other side brackets the transition with the preceding second.
    expected = [4906, 5283, 60010, 60778, 65895, 66845, 71869, 72799, 77905, 78758, 83940, 84649]
    assert length(windows) == 6

    for {w, [a, b]} <- Enum.zip(windows, Enum.chunk_every(expected, 2)) do
      assert w.starts_at_s >= a - 1 - 2 and w.starts_at_s <= a + 2
      assert w.ends_at_s >= b - 1 - 2 and w.ends_at_s <= b + 2
      assert w.entry["type"] == "entry" and w.exit["type"] == "exit"
      assert w.peak.value >= 130
    end
  end

  test "coincident first map knots preserve the common ordinate" do
    # Both rows straddling scaled L=9742 have first increment 2662.
    # At 0.25 MeV both peaks are 7601 and the first step is 256.
    m = Orbit.model(:ae8max)
    s = TrappedFlux.lookup(m, [{4.639272112937031, 3.600199576745653}], [0.1, 0.25])
    assert_in_delta Spectrum.cell(s, 0, 1).integral, 10 ** ((7601 - 256) / 1024), 1.0e-6
    assert_in_delta Spectrum.cell(s, 0, 0).differential, 180_598_986.6714, 0.01
  end
end
