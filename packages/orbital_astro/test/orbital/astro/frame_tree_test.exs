defmodule Orbital.Astro.FrameTreeTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.FrameTransform, as: F
  alias Orbital.Astro.EarthOrientation.{CIPTable, Parameters, Matrix, Model}
  alias Orbital.Foundation.{Epoch, Frame, StateVector, CentralBody, Vector3}

  defp close(a, b, tol), do: assert(Vector3.norm(Vector3.subtract(a, b)) < tol)
  defp params(values), do: elem(Parameters.new(values), 1)

  test "every directed path reproduces independent PyERFA states (dev/frame_reference.py)" do
    frames = [
      Frame.gcrf(),
      Frame.earth_inertial_j2000(),
      Frame.mod(),
      Frame.tod(),
      Frame.itrf(),
      Frame.teme()
    ]

    p =
      params(%{
        ut1_utc_s: 0.317,
        xp_arcsec: 0.15,
        yp_arcsec: -0.27,
        dx_mas: 0.22,
        dy_mas: -0.14,
        lod_s: 0.0013
      })

    utc = Epoch.new!(800_000_000, :utc)
    {:ok, table} = CIPTable.build(800_000_000, 800_086_400)
    truth = File.read!(Path.expand("../../fixtures/frames.json", __DIR__)) |> :json.decode()

    # Tight enough to distinguish the modern TIO locator from Vallado's zero.
    {:ok, teme_fixed} = F.prepare(Frame.teme(), Frame.itrf(), utc, p)

    for {row, i} <- Enum.with_index(truth["teme_to_itrf_matrix"]) do
      close(elem(teme_fixed.matrix, i), List.to_tuple(row), 8.0e-14)
    end

    for src <- frames, dst <- frames, src != dst, source <- [:exact, table] do
      [r, v] = Enum.map(truth[Atom.to_string(src.name)], &List.to_tuple/1)
      [want_r, want_v] = Enum.map(truth[Atom.to_string(dst.name)], &List.to_tuple/1)
      state = StateVector.new!(r, v, utc, src)

      if (src == Frame.itrf() and dst in Enum.take(frames, 2)) or
           (dst == Frame.itrf() and src in Enum.take(frames, 2)) do
        native = F.Kinematic.transform(state, dst, {:iers, p, source}, nil)

        if source == :exact do
          assert is_nil(native)
        else
          assert {:ok, _, {position, velocity}} = native
          close(position, want_r, 2.0e-8)
          close(velocity, want_v, 2.0e-11)
        end
      end

      {:ok, result} = F.transform(state, dst, CentralBody.earth(), {:iers, p, source})

      assert :teme_vallado_rev2_gmst82 in result.evidence.known_limits ==
               :teme in [src.name, dst.name]

      assert result.evidence.round_trip.within_tolerance
      close(result.state.position_km, want_r, 2.0e-8)
      close(result.state.velocity_km_s, want_v, 2.0e-11)
    end

    assert {:error, {:unsupported_frame_transform, _}} =
             F.prepare(Frame.teme(), Frame.itrf(), utc, :model_only)

    assert {:error, {:unsupported_frame_transform, _}} =
             F.prepare(Frame.mod(), Frame.tod(), utc, :frame_bias)

    assert {:error, {:unsupported_frame_transform, _}} =
             F.prepare(%{Frame.tod() | orientation: :fk5}, Frame.gcrf(), utc, p)

    assert {:ok, _} = F.prepare(Frame.mod(), Frame.tod(), utc, :model_only)
  end

  test "a direct TEME reduction uses no CIP but a prepared timeline enforces its span" do
    alias Orbital.Astro.EarthOrientation.Timeline
    epoch = Epoch.new!(800_000_000, :tt)
    {:ok, t} = Timeline.prepare(:nominal, epoch, Epoch.add(epoch, 60))
    {:ok, p, _} = Timeline.parameters(t, epoch)
    later = Epoch.add(epoch, 61)
    assert {:ok, _} = F.prepare(Frame.teme(), Frame.itrf(), later, {:iers, p, t.cip})

    assert {:error, {:unsupported_time, :outside_cip_table}} =
             F.prepare(Frame.teme(), Frame.itrf(), later, t)

    assert {:ok, _} = F.prepare(Frame.teme(), Frame.itrf(), epoch, t)
  end

  test "Vallado AIAA 2006-6753 Rev 2 Appendix C, GMST-only TEME of date" do
    epoch =
      Epoch.new!(
        Date.diff(~D[2004-04-06], ~D[2000-01-01]) * 86400 - 43200 + 7 * 3600 + 51 * 60 + 28.386,
        :utc
      )

    p =
      params(%{
        ut1_utc_s: -0.439961,
        xp_arcsec: -0.140682,
        yp_arcsec: 0.333309,
        dx_mas: 0,
        dy_mas: 0,
        lod_s: 0
      })

    {:ok, tx} = F.prepare(Frame.teme(), Frame.itrf(), epoch, p)

    {r, v} =
      F.apply(
        tx,
        {5094.18016210, 6127.64465950, 6380.34453270},
        {-4.746131487, 0.785818041, 5.531931288}
      )

    # Independent GMST82 reductions give a 13.3 mm residual at the printed inputs
    # and about 8 mm even with the more precise epoch and DUT1. The 20 mm
    # bound reflects the published example. Its velocity also omits LOD.
    close(r, {-1033.47938300, 7901.29527540, 6380.35659580}, 2.0e-5)
    close(v, {-3.225636520, -2.872451450, 5.531924446}, 3.0e-8)
  end

  test "interpolated true equinox and nominal CIO paths agree over a leap year" do
    start = 760_000_000
    {:ok, table} = CIPTable.build(start, start + 366 * 86400)

    for day <- 0..365 do
      tt = start + day * 86400 + rem(day * 12347 + 7200, 86400)
      {:ok, m} = CIPTable.tod(table, tt)
      exact = Model.pnm06a(Model.centuries(tt))
      {x, y, s} = Model.xys(tt)
      cio = Matrix.multiply(Matrix.rz(Model.era(tt)), Model.celestial(x, y, s))
      equinox = Matrix.multiply(Matrix.rz(Model.gst06(tt, tt)), exact)

      for i <- 0..2 do
        close(elem(m, i), elem(exact, i), 1.0e-13)
        close(elem(cio, i), elem(equinox, i), 2.0e-15)
      end
    end
  end
end
