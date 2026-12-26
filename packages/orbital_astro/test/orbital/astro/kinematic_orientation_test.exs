defmodule Orbital.Astro.KinematicOrientationTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation, FrameTransform, ScalarOrientation}
  alias EarthOrientation.{Interpolation, Matrix, Model, Series, Timeline}
  alias Orbital.Foundation.{Epoch, Frame}

  setup_all do
    {:ok, series} = Series.parse(File.read!("test/fixtures/earth_orientation/observed_2024.txt"))
    first = Epoch.new!((60401 - 51544.5) * 86400, :utc)
    {:ok, timeline} = Timeline.prepare(series, first, Epoch.add(first, 864_000))
    {:ok, fixed} = Series.parameters(series, first, :allow)
    {:ok, timeline: timeline, first: first, fixed: fixed}
  end

  test "the selected six knots differentiate a quintic at and between knots" do
    # A different data set beyond each end makes the right-hand stencil observable.
    knots = for i <- -2..4, do: {i ** 5 * 1.0, i * 1.0, if(i == -2, do: 120.0, else: 0.0)}
    samples = List.to_tuple(knots)

    for u <- [0.0, 0.125, 0.75, 1.0] do
      {position, {dx, dy, dz}} = Interpolation.sample(samples, 1800 * u, 0, 1800, true)
      assert {^position, _} = Interpolation.sample(samples, 1800 * u, 0, 1800, false)
      assert_in_delta dx, 5 * u ** 4 / 1800, 1.0e-17
      assert_in_delta dy, 1 / 1800, 1.0e-18
      if u == 0, do: assert_in_delta(dz, 6 / 1800, 1.0e-18)
      if u == 1, do: assert(dz == 0)
    end
  end

  test "station preparation matches evidence at boundaries and interior epochs", %{
    timeline: tl,
    first: first
  } do
    for seconds <- [0, 1800, 14400, 86400, 86400.001, 864_000],
        frame <- [Frame.gcrf(), Frame.earth_inertial_j2000()] do
      e = Epoch.add(first, seconds)
      {:ok, p, _} = Timeline.parameters(tl, e)
      {:ok, expected} = FrameTransform.prepare(Frame.itrf(), frame, e, {:iers, p, tl.cip})
      assert {:ok, ^expected, ^p} = FrameTransform.Tree.from_itrf(tl, e, frame)
      assert {:ok, ^expected} = FrameTransform.prepare(Frame.itrf(), frame, e, tl)
      {:ok, r} = Timeline.rotation_at(tl, e, frame)
      {:ok, q} = Timeline.position_at(tl, e, frame)
      assert %{r | rate: nil, omega: nil} === q
    end
  end

  test "both modes preserve the scalar series and matrix arithmetic on this host", %{
    timeline: tl,
    first: first
  } do
    for j <- 1..2000//53 do
      e = Epoch.add(first, j * 431.97)
      {:ok, p, _} = Timeline.parameters(tl, e)
      tt = Epoch.to_seconds(Epoch.convert!(e, :tt, EarthOrientation.Parameters.time_options(p)))
      {x, y, s} = values = ScalarOrientation.xys(tt)
      assert Model.xys(tt) === values
      {^values, expected} = ScalarOrientation.xys_rates(tt)
      {^values, actual} = Model.xys_rates(tt)
      assert_rates(actual, expected)
      assert Model.celestial(x, y, s) === ScalarOrientation.celestial(x, y, s)
      sp = Model.sp(Model.centuries(tt))

      assert Model.polar(p.xp_rad, p.yp_rad, sp) ===
               ScalarOrientation.polar(p.xp_rad, p.yp_rad, sp)

      for mode <- [:state, :position] do
        scalar = ScalarOrientation.rotation(e, p, mode)
        {:ok, r} = EarthOrientation.rotation(e, p, :exact, mode)
        assert %{r | omega: scalar.omega} === scalar
        if mode == :state, do: assert_rates(r.omega, scalar.omega)
      end
    end
  end

  defp assert_rates(actual, expected) do
    for i <- 0..2, do: assert_in_delta(elem(actual, i), elem(expected, i), 3.0e-26)
  end

  test "native rotation uses the host's separate scalar sine and cosine", %{
    timeline: tl,
    first: first
  } do
    for j <- 1..2000 do
      e = Epoch.add(first, j * 431.97)
      {:ok, p, _} = Timeline.parameters(tl, e)
      {:ok, r} = Timeline.position_at(tl, e, Frame.gcrf())
      {:ok, {x, y, s}} = EarthOrientation.CIPTable.lookup(tl.cip, Epoch.to_seconds(r.tt))
      q = Model.celestial(x + p.dx_rad, y + p.dy_rad, s)
      era = Model.era(Epoch.to_seconds(e), p.supplied.ut1_utc_s)
      assert Matrix.spin(Matrix.rz(era), q) === r.to_tirs
    end
  end

  # The original scalar implementation used the host libm. Cross-platform
  # comparisons use the reference suites and the same-host check above.
  if :os.type() == {:unix, :darwin} and
       String.starts_with?(to_string(:erlang.system_info(:system_architecture)), "aarch64") do
    test "scalar arm64 Darwin matrix bits survive native evaluation", %{
      timeline: tl,
      first: first,
      fixed: p
    } do
      for line <- File.stream!("test/fixtures/rotation_bits.txt") do
        [index, hex] = String.split(line)
        j = String.to_integer(index)
        e = Epoch.add(first, j * 431.97)
        {:ok, r} = Timeline.rotation_at(tl, e, Frame.gcrf())
        matrices = both(tl, e, Frame.gcrf()) ++ [r.to_tirs, r.from_tirs]

        extra =
          cond do
            j == 382 ->
              both(tl, e, Frame.earth_inertial_j2000())

            rem(j, 4) == 1 ->
              {:ok, exact} = EarthOrientation.rotation(e, p)
              {:ok, pos} = EarthOrientation.position_rotation(e, p, :exact)
              assert %{exact | rate: nil, omega: nil} === pos
              [exact.to_tirs, exact.from_tirs]

            true ->
              []
          end

        actual =
          for m <- matrices ++ extra,
              row <- Tuple.to_list(m),
              x <- Tuple.to_list(row),
              into: <<>>,
              do: <<x::float>>

        assert actual == Base.decode16!(hex)
      end
    end

    defp both(tl, e, frame) do
      for {src, dst} <- [{frame, Frame.itrf()}, {Frame.itrf(), frame}] do
        {:ok, tr} = FrameTransform.prepare(src, dst, e, tl)
        tr.matrix
      end
    end
  end
end
