defmodule Orbital.Astro.EarthOrientationTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation, FrameTransform}
  alias Orbital.Astro.EarthOrientation.{CIPTable, Parameters, Model, Matrix}
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Vector3, CentralBody}
  @zero %{ut1_utc_s: 0, xp_arcsec: 0, yp_arcsec: 0, dx_mas: 0, dy_mas: 0, lod_s: 0}

  defp params(map) do
    {:ok, p} = Parameters.new(map)
    p
  end

  defp epoch(date, seconds),
    do: Epoch.new!(Date.diff(date, ~D[2000-01-01]) * 86400 - 43200 + seconds, :utc)

  defp vector_close({a, b, c}, {x, y, z}, tol) do
    assert_in_delta a, x, tol
    assert_in_delta b, y, tol
    assert_in_delta c, z, tol
  end

  defp matrix_close(a, b, tol), do: Enum.each(0..2, &vector_close(elem(a, &1), elem(b, &1), tol))

  test "SOFA Earth Attitude cookbook section 5.5, 2007 April 5 at noon UTC" do
    e = epoch(~D[2007-04-05], 43200)

    p =
      params(%{
        ut1_utc_s: -0.072073685,
        xp_arcsec: 0.0349282,
        yp_arcsec: 0.4833163,
        dx_mas: 0.1750,
        dy_mas: -0.2259,
        lod_s: 0
      })

    {:ok, r} = EarthOrientation.rotation(e, p)
    assert_in_delta Epoch.to_seconds(r.tt) - Epoch.to_seconds(e), 65.184, 2.0e-8
    assert_in_delta Epoch.to_seconds(r.ut1) - Epoch.to_seconds(e), -0.072073685, 2.0e-8
    {x, y, s} = Model.xys(Epoch.to_seconds(r.tt))
    x = x + p.dx_rad
    y = y + p.dy_rad
    assert_in_delta x, 0.000712264729599, 5.0e-16
    assert_in_delta y, 0.000044385250426, 5.0e-16
    assert_in_delta s * 648_000 / :math.pi(), -0.002200475, 5.0e-10

    matrix_close(
      Model.celestial(x, y, s),
      {{0.999999746339445, -0.000000005138822, -0.000712264730072},
       {-0.000000026475227, 0.999999999014975, -0.000044385242827},
       {0.000712264729599, 0.000044385250426, 0.999999745354420}},
      7.0e-16
    )

    assert_in_delta Model.era(Epoch.to_seconds(e), p.supplied.ut1_utc_s) * 180 / :math.pi(),
                    13.318492966097,
                    8.0e-13

    matrix_close(
      r.to_tirs,
      {{0.973104317573127, 0.230363826247709, -0.000703332818845},
       {-0.230363798804182, 0.973104570735574, 0.000120888549586},
       {0.000712264729599, 0.000044385250426, 0.999999745354420}},
      3.0e-15
    )

    m = Matrix.multiply(r.from_tirs, r.to_tirs)

    matrix_close(
      m,
      {{0.973104317697535, 0.230363826239128, -0.000703163482198},
       {-0.230363800456037, 0.973104570632801, 0.000118545366625},
       {0.000711560162668, 0.000046626403995, 0.999999745754024}},
      3.0e-15
    )

    matrix_close(
      Matrix.multiply(m, Matrix.transpose(m)),
      {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}},
      1.0e-15
    )

    {a, b, c} = m
    assert_in_delta Vector3.dot(a, Vector3.cross(b, c)), 1, 1.0e-15
  end

  test "Vallado, Seago & Seidelmann, AAS 06-134, pp. 17–18, corrected CIO state" do
    # The published CIO reduction predates the final 2006 model. Allow 1 cm
    # and 0.01 mm/s per component against the 7/9 decimal km and km/s table.
    e = epoch(~D[2004-04-06], 7 * 3600 + 51 * 60 + 28.386009)

    p =
      params(%{
        ut1_utc_s: -0.439962,
        xp_arcsec: -0.140682,
        yp_arcsec: 0.333309,
        dx_mas: -0.199,
        dy_mas: -0.252,
        lod_s: 0.001556
      })

    s =
      StateVector.new!(
        {5102.5089530, 6123.0113955, 6378.1369371},
        {-4.743220161, 0.790536492, 5.533755724},
        e,
        Frame.gcrf()
      )

    assert {:ok, %{state: t, evidence: evidence}} =
             FrameTransform.transform(s, Frame.itrf(), CentralBody.earth(), p)

    vector_close(t.position_km, {-1033.4793830, 7901.2952754, 6380.3565958}, 1.0e-5)
    # Compare in the published frozen-pole convention by removing the additional spin.
    {:ok, r} = EarthOrientation.rotation(e, p)
    extra = Vector3.subtract(r.omega, Matrix.rotate(r.from_tirs, {0, 0, r.rate}))
    frozen = Vector3.add(t.velocity_km_s, Vector3.cross(extra, t.position_km))
    vector_close(frozen, {-3.225636520, -2.872451450, 5.531924446}, 1.0e-8)
    assert evidence.eop == p.supplied
    assert evidence.round_trip.within_tolerance
    assert evidence.cip_source == :exact
    assert t.epoch == e
    {:ok, %{state: recovered}} = FrameTransform.transform(t, s.frame, CentralBody.earth(), p)
    vector_close(recovered.velocity_km_s, s.velocity_km_s, 1.0e-14)
  end

  test "isolated pole offsets and rate corrections have the expected signs" do
    e = Epoch.new!(0, :tt)

    rot = fn change ->
      {:ok, r} = EarthOrientation.rotation(e, params(Map.merge(@zero, change)))
      r
    end

    base = rot.(%{})
    pole = {0, 0, 1}
    assert elem(Matrix.rotate(rot.(%{xp_arcsec: 1}).from_tirs, pole), 0) > 0
    assert elem(Matrix.rotate(rot.(%{yp_arcsec: 1}).from_tirs, pole), 1) < 0
    assert elem(elem(rot.(%{dx_mas: 1}).to_tirs, 2), 0) > elem(elem(base.to_tirs, 2), 0)
    assert elem(elem(rot.(%{dy_mas: 1}).to_tirs, 2), 1) > elem(elem(base.to_tirs, 2), 1)
    assert rot.(%{lod_s: 0.001}).rate < base.rate
  end

  test "fixed bias forward and transpose bridge the two inertial frames to ITRF" do
    g = StateVector.new!({7000, -200, 300}, {1, 7.5, -2}, Epoch.new!(0, :tt), Frame.gcrf())
    body = CentralBody.earth()

    {:ok, %{state: j}} =
      FrameTransform.transform(g, Frame.earth_inertial_j2000(), body, :frame_bias)

    # Independent ERFA bp06 first row dotted with a non-axis-aligned vector.
    cases = File.read!("standard_suites/erfa/cases.json") |> JSON.decode!()
    [xx, xy, xz | _] = Enum.map(cases["bp06"]["checks"], & &1["expected"])
    assert_in_delta elem(j.position_km, 0), xx * 7000 + xy * -200 + xz * 300, 1.0e-12

    {:ok, %{state: g2}} = FrameTransform.transform(j, g.frame, body, :frame_bias)
    vector_close(g2.position_km, g.position_km, 3.0e-12)
    p = params(@zero)
    {:ok, %{state: a}} = FrameTransform.transform(g, Frame.itrf(), body, p)
    {:ok, %{state: b}} = FrameTransform.transform(j, Frame.itrf(), body, p)
    vector_close(a.position_km, b.position_km, 3.0e-12)
    {:ok, %{state: j2}} = FrameTransform.transform(a, j.frame, body, p)
    vector_close(j2.velocity_km_s, j.velocity_km_s, 1.0e-14)
  end

  test "all epoch scales preserve state metadata and use the same physical orientation" do
    utc = epoch(~D[2020-02-29], 35000)
    p = params(%{@zero | ut1_utc_s: -0.17})
    {:ok, reference} = EarthOrientation.rotation(utc, p)

    for scale <- Epoch.scales() do
      e = Epoch.convert!(utc, scale, ut1_utc: -0.17)
      s = StateVector.new!({6000, 2000, 3000}, {1, 7, -1}, e, Frame.gcrf())
      {:ok, %{state: t}} = FrameTransform.transform(s, Frame.itrf(), CentralBody.earth(), p)
      assert t.epoch == e

      vector_close(
        t.position_km,
        EarthOrientation.position(reference, s.position_km, :forward),
        1.0e-7
      )
    end

    assert {:ok, _} = EarthOrientation.rotation(epoch(~D[1960-01-01], 0), p)
    old = epoch(~D[1959-12-31], 0)
    assert EarthOrientation.rotation(old, p) == Epoch.convert(old, :tt)
    leap = Epoch.add(Epoch.convert!(epoch(~D[2017-01-01], 0), :tai), -1)
    assert {:error, _} = reason = Epoch.convert(leap, :utc)
    assert EarthOrientation.rotation(leap, p) == reason
  end

  test "CIP table covers its closed TT span, including short spans and private edge stencils" do
    {:ok, t} = CIPTable.build(0, 366 * 86400)

    for tt <- [
          0,
          0.0001,
          14400,
          366 * 86400 - 0.001,
          366 * 86400 | for(i <- 0..365, do: i * 86400 + rem(12347 * i + 7200, 86400))
        ] do
      {:ok, v} = CIPTable.lookup(t, tt)
      vector_close(v, Model.xys(tt), 4.85e-12)
    end

    for tt <- [-1, 366 * 86400 + 1],
        do: assert({:error, {:unsupported_time, :outside_cip_table}} == CIPTable.lookup(t, tt))

    assert {:ok, short} = CIPTable.build(1, 1)
    assert {:ok, _} = CIPTable.lookup(short, 1)
    s = StateVector.new!({6000, 2000, 3000}, {1, 7, -1}, Epoch.new!(1, :tt), Frame.gcrf())

    assert {:ok, %{evidence: %{cip_source: %{degree: 5, step_s: 14400}}}} =
             FrameTransform.transform(
               s,
               Frame.itrf(),
               CentralBody.earth(),
               {:iers, params(@zero), short}
             )
  end

  test "facade capabilities distinguish path limits and cover each supported pair once" do
    caps = FrameTransform.capabilities()

    %{graph: graph, iers_cio: cio, iers: iers, model_only: nominal} =
      caps.paths

    assert caps.supported_time_scales == Epoch.scales()

    assert length(Enum.uniq(caps.supported_frame_pairs)) ==
             length(graph.frames) * (length(graph.frames) - 1)

    assert iers.supported_frame_pairs -- caps.supported_frame_pairs == []
    assert length(nominal.supported_frame_pairs) == 30
    assert length(caps.paths.fk5.supported_frame_pairs) == 30

    assert length(cio.supported_frame_pairs) == 4
    assert Enum.all?(cio.supported_frame_pairs, fn p -> :itrf in [p.source, p.target] end)
    refute :no_precession_nutation_or_polar_motion in caps.known_limits
  end

  test "malformed IERS inputs are distinguished from unsupported frame pairs" do
    s = StateVector.new!({7000, 0, 0}, {0, 7, 0}, Epoch.new!(0, :tt), Frame.gcrf())

    transform = fn policy ->
      FrameTransform.transform(s, Frame.itrf(), CentralBody.earth(), policy)
    end

    assert {:error, {:invalid_input, :earth_orientation_parameters}} =
             transform.({:iers, nil, :exact})

    assert {:error, {:invalid_input, :cip_source}} = transform.({:iers, params(@zero), nil})
  end

  test "all EOP fields are required and DUT1 is in the UTC convention" do
    for key <- Map.keys(@zero), do: assert({:error, _} = Parameters.new(Map.delete(@zero, key)))

    for dut1 <- [-0.9, 0.9, 37],
        do: assert({:error, _} = Parameters.new(%{@zero | ut1_utc_s: dut1}))
  end
end
