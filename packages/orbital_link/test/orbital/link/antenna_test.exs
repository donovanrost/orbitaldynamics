defmodule Orbital.Link.AntennaTest do
  use ExUnit.Case, async: true
  alias Orbital.Link.{Antenna, Polarization}
  alias Orbital.Link.Antenna.{Mount, Table}
  alias Orbital.Link.DownlinkLinkBudget.AntennaTerms
  alias Orbital.Foundation.Quaternion
  doctest Antenna
  doctest Polarization

  test "published aperture gains, empirical beamwidth and two HPBW conventions" do
    # Ippolito, Satellite Communications Systems Engineering (2008), p. 56,
    # Table 4.2, aperture efficiency 0.55; whole-dB published precision.
    for {d, f, g} <- [{1, 12, 39}, {3, 12, 49}, {6, 24, 61}, {10, 24, 65}] do
      assert_in_delta Antenna.aperture_gain_dbi(d, f * 1.0e9, 0.55), g, 0.5
    end

    assert_in_delta Antenna.aperture_gain_dbi(1, 12.0e9, 0.6), 39.77, 0.01
    assert_in_delta Antenna.aperture_gain_dbi(1.2, 12.0e9, 0.6), 41.36, 0.02
    assert_in_delta Antenna.half_power_beamwidth_deg(1.2, 12.0e9), 1.46, 0.01

    assert_in_delta Antenna.pointing_loss_db(Antenna.cosine_hpbw(10, 60, -30), 30),
                    10 * :math.log10(2),
                    1.0e-13

    g = Antenna.gaussian(10, 60, -30)

    for t <- [0, 15, 30, 60] do
      loss = Antenna.pointing_loss_db(g, t)
      assert_in_delta loss, 12 * (t / 60) ** 2, 1.0e-13
      # Basilisk 2.12.2 simpleAntenna, Radiation pattern, principal-plane cut.
      # Its exact half-power definition uses 40 log10(2), versus our rounded 12.
      assert_in_delta loss, -10 * :math.log10(:math.exp(-4 * :math.log(2) * (t / 60) ** 2)), 0.042
    end

    assert Antenna.gain_dbi(g, 180, 0) == -30
    assert Antenna.gain_dbi(Antenna.cosine(6, 2, -15), 90, 90) == -15
    # Integrate in u = cos(theta), over the forward hemisphere.
    for n <- [1, 2, 5, 10] do
      p = Antenna.cosine(10 * :math.log10(2 * (n + 1)), n, -300)
      samples = 4096

      avg =
        Enum.sum(
          for i <- 1..samples,
              u = (i - 0.5) / samples,
              do: :math.pow(10, Antenna.gain_dbi(p, {:math.sqrt(1 - u * u), 0, u}) / 10)
        ) / samples

      assert_in_delta avg / 2, 1, 1.0e-6
    end
  end

  test "half-power angle survives rounding of the axial component for narrow cosine beams" do
    width = 1.0e-7
    angle = width / 2 * :math.pi() / 180
    pattern = Antenna.cosine_hpbw(12, width, -40)
    assert_in_delta Antenna.gain_dbi(pattern, width / 2, 0), 12 - 10 * :math.log10(2), 1.0e-12

    assert_in_delta Antenna.gain_dbi(pattern, {:math.sin(angle), 0, :math.cos(angle)}),
                    12 - 10 * :math.log10(2),
                    1.0e-12
  end

  defp grid(rows) do
    "theta_deg,phi_deg,realized_gain_dbi\n" <>
      Enum.map_join(rows, "\n", fn {t, p, g} -> "#{t},#{p},#{g}" end)
  end

  @rows for t <- [0, 90, 180],
            p <- [0, 90, 180, 270],
            do: {t, p, if(t == 90, do: p / 90 - 5, else: -20)}

  test "tables reproduce nodes and interpolate periodically, preserving source identity and quantity" do
    bytes = grid(Enum.reverse(@rows) ++ [{0, 360, -20}, {90, 360, -5}, {180, 360, -20}])
    assert {:ok, table} = Table.from_csv(bytes)
    assert table.quantity == :realized_gain_dbi
    assert table.sha256 == Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)
    assert Antenna.peak_gain_dbi(table) == -2
    for {t, p, g} <- @rows, do: assert(Antenna.gain_dbi(table, t, p) == g)

    for p <- [-45, 315, 675] do
      assert Antenna.gain_dbi(table, 90, p) == -3.5
      assert Antenna.gain_dbi(table, 45, p) == -11.75
    end

    assert {:ok, cut} = Table.from_csv("theta_deg,gain_dbi\r\n180,-110\r\n0,10\r\n0,10\r\n")
    assert Antenna.gain_dbi(cut, 90, 42) == -50
    assert cut.quantity == :gain_dbi
  end

  test "bilinear interpolation converges quadratically for a smooth angular response" do
    gain = fn t, p -> :math.sin(t * :math.pi() / 180) * :math.cos(p * :math.pi() / 180) end

    errors =
      for step <- [30, 15, 5] do
        rows =
          for t <- 0..180//step,
              p <- 0..(360 - step)//step,
              do: {t, p, if(t in [0, 180], do: 0, else: gain.(t, p))}

        {:ok, table} = Table.from_csv(grid(rows))

        for(
          t <- 0..(180 - step)//step,
          p <- 0..(360 - step)//step,
          do:
            abs(
              Antenna.gain_dbi(table, t + step / 2, p + step / 2) -
                gain.(t + step / 2, p + step / 2)
            )
        )
        |> Enum.max()
      end

    [a, b, c] = errors
    assert a / b > 3.5 and b / c > 8.5
  end

  test "malformed tables fail before sampling" do
    for {bytes, error} <- [
          {grid(tl(@rows)), :missing_cells},
          {grid(@rows ++ [{0, 0, 500}]), {:conflicting_cell, 14}},
          {grid([{0, 0, 10} | tl(@rows)]), :pole_mismatch},
          {grid(@rows ++ [{0, 360, -20}, {90, 360, -10}, {180, 360, -20}]), :seam_mismatch},
          {grid(@rows ++ [{0, 360, -20}]), :missing_cells},
          {"theta_deg,gain_dbi\n0,1\n45,-1\n180,2", :theta_axis},
          {grid(for {t, p, g} <- @rows, do: {t, if(p == 90, do: 89, else: p), g}), :phi_axis},
          {"theta_deg,directivity_dbi\n0,0", :unsupported_header},
          {"theta_deg,gain_dbi\n180,NaN", {:invalid_row, 2}},
          {"theta_deg,gain_dbi\n-1,0", {:invalid_row, 2}},
          {"theta_deg,gain_dbi\n0,0,0", {:invalid_row, 2}},
          {"theta_deg,gain_dbi\n" <> String.duplicate("1", 129), {:invalid_row, 2}},
          {<<255>>, :invalid_csv},
          {:binary.copy("a", 8_388_609), :invalid_size},
          {"theta_deg,gain_dbi\n" <> :binary.copy("0,0\n", 250_001), :row_limit}
        ],
        do: assert(Table.from_csv(bytes) == {:error, error})
  end

  test "polarization overlap against independent normalized Stokes vectors" do
    for a <- [-1, -0.8, -0.1, 0, 0.5, 1],
        b <- [-1, -0.5, 0, 0.1, 0.8, 1],
        t <- [0, 18, 45, 89.9999, 90, 271, -21] do
      qw = (1 - a * a) / (1 + a * a)
      qr = (1 - b * b) / (1 + b * b)

      expected =
        (1 + qw * qr * :math.cos(t * :math.pi() / 90) + 4 * a * b / ((1 + a * a) * (1 + b * b))) /
          2

      assert_in_delta Polarization.plf(a, b, t), expected, 5.0e-16
    end

    assert Polarization.plf(0, 0, 90) == 0
    assert Polarization.plf(0, 0, 90 - 1.0e-9) > 0
    assert Polarization.plf(0.5, -0.5, 90) == 0
    assert Polarization.plf(1, -1, 44) == 0
    assert Polarization.plf(1, 1, 0) == 1
    assert_in_delta Polarization.plf(0, 0, 45), 0.5, 1.0e-15
    assert_in_delta Polarization.loss_db(Polarization.plf(0, 1, 0)), 3.0103, 1.0e-5
    e = Polarization.state(:rhcp, 4)
    {best, worst} = Polarization.plf_bounds(e, e)
    assert_in_delta best, 1, 1.0e-15
    assert_in_delta Polarization.loss_db(worst), 0.89, 0.01
    assert Polarization.loss_db(0) == :infinity
    assert Polarization.loss_db(0, 40) == 40
    assert Polarization.state(:lhcp) == -1
    assert Polarization.state(:linear) == 0
  end

  test "mounted unit directions and signed geometric tilt" do
    :rand.seed(:exsss, {10, 20, 30})

    for _ <- 1..200 do
      q = Quaternion.new!(for _ <- 1..4, do: :rand.uniform() - 0.5)
      v = Quaternion.rotate(Quaternion.increment({0, 180 * :rand.uniform(), 0}), {0, 0, 1})
      actual = Mount.direction(Mount.prepare(q), v)
      expected = Quaternion.rotate(q, v)
      for i <- 0..2, do: assert_in_delta(elem(actual, i), elem(expected, i), 1.0e-12)
    end

    tx = Mount.reference(Mount.prepare({1, 0, 0, 0}), 20)
    rx = Mount.reference(Mount.prepare(Quaternion.increment({0, 0, -10})), 0)
    assert {:ok, angle} = Polarization.relative_tilt({0, tx}, {0, rx}, {0, 0, 1}, 5)
    assert_in_delta angle, 15, 1.0e-12

    assert {:error, :undefined_major_axis} =
             Polarization.relative_tilt({0, {0, 0, 1}}, {0, rx}, {0, 0, 1})

    assert {:ok, 0.0} == Polarization.relative_tilt({1, {0, 0, 1}}, {0, rx}, {0, 0, 1})
  end

  test "projected polarization geometry is invariant under a common rotation" do
    :rand.seed(:exsss, {3, 7, 11})
    tx = {0.6, 0.8, 0}
    rx = {0, 0.6, 0.8}
    los = {0, 0, 1}
    {:ok, original} = Polarization.relative_tilt({0, tx}, {0, rx}, los)

    for _ <- 1..100 do
      q = Quaternion.new!(for _ <- 1..4, do: :rand.uniform() - 0.5)
      rotate = &Quaternion.rotate(q, &1)
      {:ok, tilt} = Polarization.relative_tilt({0, rotate.(tx)}, {0, rotate.(rx)}, rotate.(los))
      assert_in_delta tilt, original, 1.0e-12
    end
  end

  test "facing boresights preserve physical alignment, crossing and positive Faraday rotation" do
    # Antennas point along +X and -X in a common frame; both reference +Y.
    tx =
      Mount.prepare(
        Quaternion.from_direction({1, 0, 0}, {0, 1, 0})
        |> elem(1)
        |> Quaternion.inverse()
      )

    rx =
      Mount.prepare(
        Quaternion.from_direction({-1, 0, 0}, {0, 1, 0})
        |> elem(1)
        |> Quaternion.inverse()
      )

    los = {1, 0, 0}
    tx_ref = Mount.reference(tx, 0)
    rx_ref = Mount.reference(rx, 0)
    assert_in_delta elem(Mount.direction(rx, los), 2), -1, 1.0e-15
    {:ok, aligned} = Polarization.relative_tilt({0, tx_ref}, {0, rx_ref}, los)
    assert_in_delta aligned, 0, 1.0e-12
    assert Polarization.plf(0, 0, aligned) == 1
    {:ok, crossed} = Polarization.relative_tilt({0, tx_ref}, {0, Mount.reference(rx, 90)}, los)
    assert_in_delta abs(crossed), 90, 1.0e-12
    assert_in_delta Polarization.plf(0, 0, crossed), 0, 1.0e-28

    rotated = Quaternion.rotate(Quaternion.increment({25, 0, 0}), tx_ref)
    {:ok, geometric} = Polarization.relative_tilt({0, rotated}, {0, rx_ref}, los)
    {:ok, propagated} = Polarization.relative_tilt({0, tx_ref}, {0, rx_ref}, los, 25)
    assert_in_delta geometric, propagated, 1.0e-12

    assert {:error, :undefined_major_axis} =
             Polarization.relative_tilt({0, {1.0, 1.0e-9, 0}}, {0, rx_ref}, los)
  end

  test "point-budget envelope and scalar link terms" do
    terminal = {Antenna.isotropic(3), {0, 0, 1}}
    assert {:error, :no_link} = AntennaTerms.fold(terminal, terminal, 0)

    assert {:error, :peak_outside_envelope} =
             AntennaTerms.fold({Antenna.isotropic(-1), {0, 0, 1}}, terminal, 1)

    assert {:error, :loss_outside_envelope} = AntennaTerms.fold(terminal, terminal, 0.5, 298)
    assert {:ok, %{explicit_losses_db: 300.0}} = AntennaTerms.fold(terminal, terminal, 1, 300.0)
    assert AntennaTerms.eirp_dbw(10, 3, 1) == 12
    assert AntennaTerms.g_over_t_db_k(40, 100) == 20
  end
end
