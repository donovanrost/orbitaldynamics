defmodule OrbitalDynamics.OpticalCrosslinkTest do
  use ExUnit.Case, async: true
  alias Orbital.Events.Crosslink, as: C
  alias Orbital.Link.{Capacity, Optical}

  defp track(radius, phase, inc, step) do
    n = :math.sqrt(398_600.4418 / :math.pow(radius, 3))

    rows =
      for t <- 0..12000//step do
        x = radius * :math.cos(n * t + phase)
        y = radius * :math.sin(n * t + phase)

        {t, x, y * :math.cos(inc), y * :math.sin(inc), -n * y, n * x * :math.cos(inc),
         n * x * :math.sin(inc)}
      end

    C.track(C.pack(rows))
  end

  defp budget do
    tx = %{power_w: 1, beam: {:gaussian, 1.5e-5}, efficiencies: %{path: 0.8}}

    rx = %{
      diameter_m: 0.1,
      obscuration: 0.1,
      efficiencies: %{path: 0.8},
      signal_efficiencies: %{},
      fov_rad: 0.001,
      filter_nm: 1,
      bodies: %{sun: {0.00465, 300}, moon: {0.0045, 0.01}, earth: 0.1}
    }

    link = %{
      wavelength_m: 1.55e-6,
      bias_rad: 2.0e-6,
      sigma_rad: 1.0e-6,
      compensation: {:tracking, 0.0001, 0}
    }

    modes =
      for {rate, threshold} <- [{1.0e9, 2.0e-9}, {2.0e9, 8.0e-9}, {4.0e9, 5.0e-7}],
          do: %{
            channel_bps: rate,
            net_fraction: 0.8,
            detector: {:curve, threshold},
            coding_db: 0,
            implementation_db: 0
          }

    Optical.prepare(tx, rx, link, modes, %{jitter: :mean, margin_db: 0})
  end

  defp volumes(m, radius, step) do
    sky = C.environment(0, 1, [{{0, 0, 1}, {1.5e8, 0, 0}, {0, 380_000, 0}}])
    term = [kind: :fixed, mount: {1, 0, 0, 0}, attitude: :rtn, cone: :math.pi()]
    model = C.new!(left: term, right: term, height: 80)
    keys = Enum.uniq(Optical.columns(m, :ab) ++ Optical.columns(m, :ba))

    scan =
      C.scan(
        model,
        track(7000, 0, 0, step),
        track(radius, 0.2, if(radius == 7000, do: 1.2, else: 0), step),
        sky,
        columns: keys,
        acquisition_s: 4,
        chunk_steps: 237
      )

    for dir <- [:ab, :ba] do
      pass = Optical.evaluate(m, scan, direction: dir, columns: :all)
      assert length(pass.windows) == length(scan.windows)
      assert pass.windows == Optical.evaluate(m, scan, direction: dir).windows

      for i <- [0, div(pass.count, 3), pass.count - 1] do
        row = Optical.budget(m, C.at(scan, i), dir)
        for {k, x} <- C.at(pass, i), do: assert(x == Map.fetch!(row, k))
      end

      for w <- pass.windows do
        assert w.supported_bits == Capacity.supported_bits(w.segments)
        assert w.expected_bits <= w.supported_bits * 1.00000000001

        for s <- w.segments do
          assert s["starts_at_s"] >= w.usable_start_s and s["ends_at_s"] <= w.end_s
        end
      end

      Enum.sum(Enum.map(pass.windows, & &1.supported_bits))
    end
  end

  test "LEO–LEO and LEO–GEO duplex budgets agree with scalar rows and converge on finer grids" do
    m = budget()

    for r <- [7000, 42164] do
      coarse = volumes(m, r, 10)
      fine = volumes(m, r, 2)

      for {a, b} <- Enum.zip(coarse, fine) do
        assert b > 0
        assert_in_delta a, b, b * 0.0001
      end
    end
  end
end
