defmodule Orbital.Astro.FrameTransformTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.FrameTransform, as: FT
  alias FT.{Context, Graph, Prepared}
  alias Orbital.Astro.EarthOrientation.{Parameters, Matrix}
  alias Orbital.Astro.Environment.{Ephemeris, LunarOrientation, CR3BP}
  alias Orbital.Foundation.{Frame, Epoch, StateVector, CentralBody, Spacecraft, Vector3}
  alias Orbital.Astro.{Scenario, Propagators.Numerical, ForceModels.ThirdBody}
  alias Numerical.{DOP853, Gravity}

  @t 820_500_000
  @span {Epoch.new!(@t), Epoch.new!(@t + 300 * 86400)}
  @moon Frame.moon_icrf()
  @earth Frame.gcrf()
  @syn Frame.earth_moon_rotating()
  defp csv(name) do
    for row <- File.stream!("test/fixtures/cislunar/#{name}.csv") do
      for entry <- String.split(String.trim(row), ","), do: elem(Float.parse(entry), 0)
    end
  end

  setup_all do
    {:ok, l} = LunarOrientation.prepare(:bundled, {Epoch.new!(-43200), Epoch.new!(1_609_761_600)})
    {:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")
    {:ok, e} = Parameters.new(Map.new([:dpsi_mas, :deps_mas | Parameters.fields()], &{&1, 0.0}))

    pairs =
      for a <- FT.capabilities().supported_bodies,
          b <- FT.capabilities().supported_bodies,
          a < b,
          do: {a, b}

    {:ok, c} = Context.prepare(k, pairs, @span, lunar: l, earth: e)
    %{c: c, k: k}
  end

  defp error(a, b), do: Vector3.norm(Vector3.subtract(a, b))

  defp transform(c, src, dst, t) do
    assert {:ok, x} = FT.prepare(src, dst, Epoch.new!(t), c)
    x
  end

  test "lunar rotations and synodic axes against independent state transforms", %{c: c} do
    for {name, src, dst, tol} <- [
          {"MOON_PA", @moon, Frame.moon_pa(), 1.0e-12},
          {"MOON_ME", @moon, Frame.moon_me(), 1.0e-12},
          {"IAU_MOON", @moon, Frame.iau_moon(), 1.0e-11},
          {"synodic", @earth, Frame.earth_moon_rotating(:earth), 1.0e-12}
        ],
        [t, a, b, d, e, f, g, h, i, j, x, y, z] <- csv(name) do
      p = transform(c, src, dst, t)

      for {row, expected} <- Enum.zip(Tuple.to_list(p.matrix), [{a, b, d}, {e, f, g}, {h, i, j}]),
          do: assert(error(row, expected) < tol)

      assert error(p.omega, {x, y, z}) < 1.0e-15
    end
  end

  test "synodic origin shifts transport velocity in all three centres", %{c: c} do
    centres =
      Map.new(csv("centres"), fn [t, id, x, y, z, u, v, w] ->
        {{t, trunc(id)}, {{x, y, z}, {u, v, w}}}
      end)

    for [t, a, b, d, e, f, g, h, i, j, x, y, z] <- csv("synodic"),
        {id, centre} <- [{399, :earth}, {301, :moon}, {3, :earth_moon_barycenter}] do
      {origin, speed} = Map.get(centres, {t, id}, {{0, 0, 0}, {0, 0, 0}})
      m = {{a, b, d}, {e, f, g}, {h, i, j}}
      r = {310_000, 25000, -35000}
      v = {0, 0.7, 0.1}
      p = Matrix.rotate(m, Vector3.subtract(r, origin))

      q =
        Vector3.subtract(
          Matrix.rotate(m, Vector3.subtract(v, speed)),
          Vector3.cross({x, y, z}, p)
        )

      {actual, rate} =
        Prepared.apply(transform(c, @earth, Frame.earth_moon_rotating(centre), t), r, v)

      assert error(actual, p) < 1.0e-6
      assert error(rate, q) < 2.0e-11
    end
  end

  test "full PCK and shipped excerpt agree across coverage", %{c: c} do
    if path = System.get_env("LUNAR_PCK") do
      {:ok, l} = LunarOrientation.prepare(path, {Epoch.new!(-43200), Epoch.new!(1_609_761_600)})

      for t <- -43200..1_609_761_599//345_600,
          do: assert(LunarOrientation.rotation(l, t) == LunarOrientation.rotation(c.lunar, t))
    end
  end

  test "geometric translations agree with SPICE including EME2000 bias", %{c: c} do
    [[a, b, d, e, f, g, h, i, j]] = csv("bias")
    m = {{a, b, d}, {e, f, g}, {h, i, j}}
    frames = %{301 => @moon, 3 => Frame.emb_icrf(), 10 => Frame.sun_icrf(), 0 => Frame.ssb_icrf()}

    for [t, id, x, y, z, u, v, w] <- csv("centres") do
      src = frames[trunc(id)]

      for {dst, r, s} <- [
            {@earth, {x, y, z}, {u, v, w}},
            {Frame.earth_inertial_j2000(), Matrix.rotate(m, {x, y, z}),
             Matrix.rotate(m, {u, v, w})}
          ] do
        {p, q} = transform(c, src, dst, t).offset
        assert error(p, r) < 1.0e-6
        assert error(q, s) < 1.0e-9
      end
    end
  end

  test "all graph pairs round trip, including translated rotating frames", %{c: c} do
    for t <- [@t, @t + 123_456.75, @t + 604_800], src <- Graph.frames(), dst <- Graph.frames() do
      state = StateVector.new!({2000, 300, -120}, {-0.3, 1.5, 0.1}, Epoch.new!(t), src)

      assert {:ok, %{state: moved, evidence: %{round_trip: %{within_tolerance: true}}}} =
               FT.transform(state, dst, c)

      back = transform(c, dst, src, t)
      {r, v} = Prepared.apply(back, moved.position_km, moved.velocity_km_s)
      assert error(r, state.position_km) < 2.0e-7
      assert error(v, state.velocity_km_s) < 1.0e-10
      inv = Prepared.inverse(back)
      {p, q} = Prepared.apply(Prepared.compose(inv, back), moved.position_km, moved.velocity_km_s)
      assert error(p, moved.position_km) < 3.0e-7
      assert error(q, moved.velocity_km_s) < 1.0e-10
    end
  end

  test "missing inputs, malformed kernels and extrapolation fail closed", %{c: c} do
    e = Epoch.new!(@t)
    assert {:error, {:missing_frame_data, :ephemeris}} = FT.prepare(@earth, @moon, e, %Context{})

    assert {:error, {:missing_frame_data, :lunar_orientation}} =
             FT.prepare(@moon, Frame.moon_pa(), e, %Context{})

    assert {:error, {:missing_frame_data, :earth_orientation}} =
             FT.prepare(@moon, Frame.itrf(), e, %Context{})

    assert {:error, :outside_lunar_coverage} =
             FT.prepare(@moon, Frame.moon_me(), Epoch.new!(-43201), c)

    assert {:error, {:outside_ephemeris_coverage, _, _, _}} =
             FT.prepare(@moon, @earth, Epoch.add(e, -1), c)

    assert {:error, {:unsupported_frame_transform, _}} =
             FT.prepare(%{@moon | center: :sun}, @moon, e, c)

    path = "priv/lunar/lunar-pa-2000-2050.bpc"

    assert {:error, {:kernel_digest_mismatch, :file}} =
             LunarOrientation.prepare(path, @span, expect_sha256: "bad")

    <<prefix::binary-size(2088), _::32, tail::binary>> = File.read!(path)

    assert {:error, :unsupported_lunar_kernel} =
             LunarOrientation.prepare(
               {:binary, <<prefix::binary, 31006::little-32, tail::binary>>},
               @span
             )

    assert {:error, {:malformed_daf, :id_word}} = Ephemeris.load(path)
    assert {:ok, _} = FT.prepare(@moon, Frame.iau_moon(), e, %Context{})
  end

  defp integrate(initial, body, bodies, times, step) do
    s =
      Scenario.new!("lunar", Spacecraft.new!("craft", 100), initial,
        central_body: body,
        duration_s: List.last(times),
        output_step_s: step
      )

    forces = [{Gravity, []}, {ThirdBody, bodies}]

    assert {:ok, traj} =
             Numerical.propagate_at(
               s,
               forces,
               {DOP853,
                [
                  max_step_s: step,
                  rel: 1.0e-14,
                  abs_position_km: 1.0e-11,
                  abs_velocity_km_s: 1.0e-14
                ]},
               times
             )

    traj.states
  end

  test "low and high lunar arcs against independent direct third-body integration", %{k: k} do
    bodies =
      for {target, gm} <- [earth: 398_600.43550702266, sun: 132_712_440_041.27942] do
        {:ok, p} =
          Ephemeris.prepare(k, target, :moon, @span, axes: :eci_j2000, outputs: :position)

        {p, gm, "DE440"}
      end

    for {name, step} <- [{"low", 40}, {"high", 300}] do
      [[_, x, y, z, u, v, w] | _] = rows = csv(name)
      initial = StateVector.new!({x, y, z}, {u, v, w}, Epoch.new!(@t), Frame.moon_eme2000())
      states = integrate(initial, CentralBody.moon(), bodies, Enum.map(rows, &hd/1), step)

      errors =
        for {s, [_, a, b, d, i, j, l]} <- Enum.zip(states, rows),
            do: {error(s.position_km, {a, b, d}), error(s.velocity_km_s, {i, j, l})}

      assert Enum.all?(errors, fn {r, v} -> r < 1.0e-6 and v < 1.0e-9 end)
    end
  end

  defp jacobi(sys, {{x, y, z}, v}) do
    a = Vector3.norm({x + sys.mu, y, z})
    b = Vector3.norm({x + sys.mu - 1, y, z})
    x * x + y * y + 2 * ((1 - sys.mu) / a + sys.mu / b) - Vector3.dot(v, v)
  end

  test "JPL northern L1 halo closes and conserves Jacobi in either integration centre" do
    sys = %CR3BP{}
    period = 2.7430007981241529 * sys.time_s
    times = for i <- 0..200, do: period * (i / 200)
    pairs = [moon: :earth, earth: :earth_moon_barycenter, moon: :earth_moon_barycenter]
    {:ok, c} = Context.prepare(sys, pairs, {Epoch.new!(0), Epoch.new!(period + 1)})

    pv =
      {{0.82339081983651485, -1.9017764504099543e-28, 0.0009894136623591},
       {-2.3545391932685812e-15, 0.12634272983881797, 2.2367029429442455e-16}}

    start = CR3BP.from_normalized(sys, pv, Epoch.new!(0))
    ref = 3.17434351933012
    assert_in_delta jacobi(sys, CR3BP.to_normalized(sys, start)), ref, 1.0e-12

    [a, b] =
      for {center, other, frame} <- [
            {:earth, :moon, Frame.earth_inertial_j2000()},
            {:moon, :earth, Frame.moon_eme2000()}
          ] do
        {:ok, %{state: initial}} = FT.transform(start, frame, c)
        body = CentralBody.new!(center, CR3BP.gm(sys, center))
        h = CR3BP.source(sys, other, center, :eci_j2000)
        states = integrate(initial, body, [{h, CR3BP.gm(sys, other), "circular"}], times, 900)

        results =
          for s <- states do
            {:ok, %{state: r}} = FT.transform(s, @syn, c)
            assert abs(jacobi(sys, CR3BP.to_normalized(sys, r)) / ref - 1) < 1.0e-10
            r
          end

        closure = error(List.last(results).position_km, start.position_km)
        assert closure < 1.0e-5
        results
      end

    swap = Enum.zip_with(a, b, &error(&1.position_km, &2.position_km)) |> Enum.max()
    assert swap < 1.0e-5
  end
end
