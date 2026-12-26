defmodule Orbital.Astro.ForceModels.TidalGravityTest do
  use ExUnit.Case, async: true

  alias Orbital.Astro.{
    Scenario,
    Environment.Ephemeris,
    ForceModels.GravityField,
    Propagators.Numerical
  }

  alias Orbital.Astro.EarthOrientation.{Timeline, Series}
  alias Orbital.Astro.Tides.{Arguments, Phases}
  alias GravityField.{Coefficients, Admittance, Solid, TideTable, Tides}
  alias GravityField.Kernel, as: K
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Spacecraft, Vector3}
  @dir "../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_tidal_gravity/"
  @mu 398_600.4415
  @radius 6378.1363
  @gm [1.32712440018e11, 4902.800066]
  @pos {6800.0, 1050.0, -720.0}
  @time (61345 - 51544.5) * 86400 + 37
  @epoch Epoch.new!(0, :tt)
  @sample "255.555 M2 2 0 1.0 2.0 3.0 4.0\n"

  defp error(a, b), do: Enum.zip_with(a, b, fn x, y -> abs(x - y) end) |> Enum.max()

  defp bodies do
    rows =
      for line <- File.stream!("test/fixtures/station_motion/bodies.txt"),
          do:
            String.split(line) |> Enum.take(3) |> Enum.map(&String.to_float/1) |> List.to_tuple()

    Enum.zip(rows, @gm)
  end

  test "raw Orekit coefficient triangles, acceleration and analytic Hessian in ITRF" do
    {:ok, table} = TideTable.load(@dir <> "synthetic.dat", :ocean, degree: 3)
    rows = File.stream!(@dir <> "reference.csv")
    assert Enum.count(rows) == 24

    for line <- rows do
      [name | row] = String.split(String.trim(line), ",")

      [tt, u, m1, m2, x, y, z, ax, ay, az, xx, xy, xz, yy, yz, zz | cs] =
        Enum.map(row, &String.to_float/1)

      args = Arguments.at(:conventional, tt, u)

      terms =
        case name do
          "pole" ->
            %{{2, 1} => Solid.pole({m1, m2})}

          "ocean_pole" ->
            %{{2, 1} => Solid.ocean_pole({m1, m2})}

          "ocean" ->
            TideTable.terms(table, args)

          _ ->
            Solid.terms(
              bodies(),
              @radius,
              @mu,
              if(name == "zero", do: -Solid.permanent(), else: 0.0),
              if(name != "step1", do: args)
            )
        end

      n = if name == "ocean", do: 3, else: 4

      coeff =
        for i <- 2..n, j <- 0..i, v <- Tuple.to_list(Map.get(terms, {i, j}, {0.0, 0.0})), do: v

      assert length(cs) == length(coeff)
      assert error(coeff, cs) < 3.0e-21
      k = K.prepare(terms, n, n, @radius, @mu)
      {a, b, c, d, e, f, g, h} = K.partials(k, {x, y, z})
      assert error([a, b, c], [ax, ay, az]) < 1.5e-22
      assert error([d, e, f, g, h, -d - g], [xx, xy, xz, yy, yz, zz]) < 1.0e-25
    end
  end

  test "IERS 6.5a–c multipliers, rates and amplitude checks" do
    heights =
      for l <- File.stream!("priv/earth_orientation/admint.txt"), into: %{} do
        {id, [h]} = Enum.split(String.split(l), 6)
        {List.to_tuple(Enum.map(id, &String.to_integer/1)), String.to_float(h)}
      end

    args = Arguments.at(:conventional, 0, 0)

    rows =
      for l <- File.stream!("priv/earth_orientation/gravity_frequency.txt") do
        [id, f | rest] = String.split(l)
        k = Phases.multipliers(id)
        {m, s, h, p, n, ps} = k

        assert Tuple.to_list(k) ++ [p, ps, m - s - h - p - ps, h + ps, m - s - h - p + n - ps] ==
                 Enum.map(Enum.take(rest, 11), &String.to_integer/1)

        [kr, ki, ip, op] = Enum.map(Enum.drop(rest, 11), &String.to_float/1)
        df = Arguments.angle(k, args.rates) * 648_000 / :math.pi() - String.to_float(f)
        # The printed 185.355 rate is 16.12989 instead of 16.12982.
        assert abs(df) < if(id == "185.355", do: 7.3e-5, else: 1.2e-5)
        assert abs(op * kr - ip * ki) <= 0.051 * (abs(kr) + abs(ki))
        if id == "165.555", do: assert({ip, op} == {470.9, -30.2})

        case {m, heights[k]} do
          {2, _} ->
            assert {id, ip} in [{"245.655", -0.3}, {"255.555", -1.2}]

          {_, nil} ->
            assert id in ~w(165.535 166.455 166.544 166.556)

          {_, height} ->
            a = if m == 0, do: 44228, else: -31274
            assert_in_delta a * height * kr, ip, 0.06
            assert_in_delta a * height * ki, op, 0.06
        end

        m
      end

    assert Enum.frequencies(rows) == %{0 => 21, 1 => 48, 2 => 2}
    assert_in_delta Solid.permanent(), -4.20067548472e-9, 1.0e-24
  end

  # IERS desaiscopolecoef.txt row (2,1). The other zonal is synthetic.
  @desai "2 0 0 0 0 0\n2 1 -2.4325330521304e-01 5.4680741193318e-03 5.4680741193318e-03 -1.9252111185300e-01"
  test "Desai response to both basis vectors and desaiscopole2004 MJD 53005" do
    {:ok, d} = TideTable.parse(@desai, :desai, degree: 2, order: 1)

    # Desai's published R2 differs slightly from the rounded 6.24 scale.
    for w <- [{1.0, 0.0}, {0.0, 1.0}] do
      {c, s} = TideTable.terms(d, w)[{2, 1}]
      {x, y} = Solid.ocean_pole(w)
      assert_in_delta c, x, 4.1e-14
      assert_in_delta s, y, 4.1e-14
    end

    {c, s} = TideTable.terms(d, {-0.025855, 0.218986})[{2, 1}]
    assert_in_delta c, 6.451535e-12, 1.0e-18
    assert_in_delta s, -3.787732e-11, 1.0e-17
  end

  test "potential units, zonal sum, linear and explicit admittance, rescaling" do
    args = Arguments.at(:conventional, 0, 0)

    {:ok, t} =
      TideTable.parse(@sample, :ocean,
        degree: 2,
        unit: 1.0e-11,
        mu_km3_s2: 2 * @mu,
        radius_km: 2 * @radius
      )

    theta = 2 * elem(args.doodson, 0)
    {v, +0.0} = TideTable.terms(TideTable.bind(t, @mu, @radius), args)[{2, 0}]
    assert_in_delta v, 8.0e-11 * (4 * :math.cos(theta) + 6 * :math.sin(theta)), 1.0e-24
    {:ok, a} = Admittance.parse("1 0.5", ["255.555"], ["255.555", "255.545"])
    {:ok, t} = TideTable.parse(@sample, :ocean, degree: 2, unit: 1.0e-11, admittance: a)
    [{x, y}] = TideTable.factors(t, args)
    assert_in_delta x, :math.cos(theta) + 0.5 * :math.cos(theta - elem(args.doodson, 4)), 1.0e-15
    assert_in_delta y, :math.sin(theta) + 0.5 * :math.sin(theta - elem(args.doodson, 4)), 1.0e-15

    {:ok, t} =
      TideTable.parse(@sample <> "275.555 K2 2 0 1 2 3 4", :ocean,
        degree: 2,
        unit: 1.0e-11,
        admittance: :iers
      )

    {_, [{0, a}, {1, b}]} = List.keyfind(t.weights, Phases.multipliers("265.455"), 0)
    # L2 (2τ + s − p) lies between M2 (2τ) and K2 (2τ + 2s).
    {tau, s, _, p, _, _} = args.rates
    left = 2 * tau
    right = 2 * tau + 2 * s
    target = 2 * tau + s - p
    assert_in_delta a, -0.01786 / 0.63192 * (right - target) / (right - left), 1.0e-15
    assert_in_delta b, -0.01786 / 0.07996 * (target - left) / (right - left), 1.0e-15
    assert_in_delta a * 0.63192 + b * 0.07996, -0.01786, 1.0e-15
    assert Phases.multipliers("1A5.555") == {1, 5, 0, 0, 0, 0}
  end

  test "located table and matrix errors" do
    for {bytes, kind, opts, field, line} <- [
          {@sample, :ocean, [], :unit, 1},
          {"Coefficients (unit = 10^-12)\n" <> @sample, :ocean, [unit: 1.0e-11], :unit, 1},
          {@sample <> @sample, :ocean, [unit: 1.0e-11], :coefficients, 2},
          {"bad M2 2 0 1 1 1 1", :ocean, [unit: 1.0], :doodson, 1},
          {"2 1 0 x 1 0", :desai, [], :coefficients, 1},
          {"2 3 1 1 1 1", :desai, [], :indices, 1},
          {"2 x 1 1 1 1", :desai, [], :order, 1},
          {"2 1 0", :desai, [], :row, 1},
          {@desai, :desai, [degree: 7], :load_love, 1},
          {@desai, :desai, [], :coefficients, 1},
          {"", :ocean, [], :coefficients, 1}
        ] do
      assert {:error, %{field: ^field, line: ^line, reason: _}} =
               TideTable.parse(bytes, kind, Keyword.put_new(opts, :degree, 2))
    end

    for {text, cols} <- [
          {"1 0", ["255.555"]},
          {"1", ["bad"]},
          {"x", ["255.555"]},
          {"0", ["255.555"]},
          {"1 1", ["255.555", "255.555"]}
        ] do
      assert {:error, %{line: 1, field: _, reason: _}} = Admittance.parse(text, ["255.555"], cols)
    end

    {:ok, a} = Admittance.parse("1", ["165.555"], ["165.555"])

    assert {:error, %{reason: :wave_order}} =
             TideTable.parse(@sample, :ocean, unit: 1.0, degree: 2, admittance: a)
  end

  defp fixture do
    epoch = Epoch.new!(@time, :tai)
    lo = Epoch.add(epoch, -1200)
    hi = Epoch.add(epoch, 87600)

    {:ok, series} =
      Series.parse(File.read!("test/fixtures/earth_orientation/b_end.txt"), subdaily: [])

    {:ok, tl} = Timeline.prepare(series, lo, hi)
    {:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")

    solid =
      for {key, gm} <- Enum.zip([:sun, :moon], @gm) do
        {:ok, h} =
          Ephemeris.prepare(k, key, :earth, {lo, hi}, axes: :eci_j2000, outputs: :position)

        {key, {h, gm, "reference"}}
      end

    state = StateVector.new!(@pos, {0.0, 7.6, 0.8}, epoch, Frame.earth_inertial_j2000())

    scenario =
      Scenario.new!(:leo, Spacecraft.new!(:sat, 100.0), state,
        duration_s: 60.0,
        output_step_s: 60.0
      )

    field = %Coefficients{
      terms: %{{0, 0} => {0.0, 0.0}},
      description: %{
        degree: 0,
        order: 0,
        mu_km3_s2: @mu,
        radius_km: @radius,
        tide_system: :tide_free
      }
    }

    {:ok, table} = TideTable.load(@dir <> "synthetic.dat", :ocean, degree: 3)
    {:ok, d} = TideTable.parse(@desai, :desai, degree: 2, order: 1)

    {[field: field, body_frame: {:iers, tl}], scenario,
     [coefficient_epoch: @epoch, solid: solid, solid_pole: true, ocean: table, ocean_pole: d]}
  end

  test "solid tides accept fitted positions for both bodies" do
    {base, s, _} = fixture()
    epoch = s.initial_state.epoch
    window = {Epoch.add(epoch, -1200), Epoch.add(epoch, 1200)}
    {:ok, sun} = Orbital.Astro.Environment.AnalyticSun.prepare(window, outputs: :position)
    {:ok, moon} = Orbital.Astro.Environment.AnalyticMoon.prepare(window, outputs: :position)
    [gs, gm] = @gm
    solid = [sun: {sun, gs, "reference"}, moon: {moon, gm, "reference"}]
    {:ok, p} = GravityField.prepare([tides: [coefficient_epoch: @epoch, solid: solid]] ++ base, s)
    assert Enum.all?(p.description.tides.solid.bodies, &(&1.provenance["kind"] == "analytic"))
    assert Vector3.norm(GravityField.acceleration(p, @time, @pos, nil, nil)) > 0
  end

  test "explicit epoch, permanent tide and provenance" do
    {base, s, t} = fixture()

    prepare = fn system, opts ->
      f = put_in(base[:field].description.tide_system, system)
      GravityField.prepare([tides: opts] ++ f, s)
    end

    assert {:error, :invalid_tide_options} =
             prepare.(:tide_free, Keyword.delete(t, :coefficient_epoch))

    assert {:error, :tides_require_iers_body_frame} =
             GravityField.prepare(
               [
                 field: base[:field],
                 body_frame: {:uniform_rotation, s.initial_state.epoch, 0.0, 0.0},
                 tides: t
               ],
               s
             )

    for sys <- [:unknown, :mean_tide],
        do: assert({:error, :unsupported_tide_system} = prepare.(sys, t))

    {:ok, p} = prepare.(:unknown, [assume_tide_system: :zero_tide] ++ t)
    assert p.description.tides.solid.assumed_tide_system == :zero_tide
    assert p.description.tides.solid.added_c20 == -Solid.permanent()
    {:ok, free} = prepare.(:tide_free, t)
    {:ok, zero} = prepare.(:zero_tide, t)
    {:ok, z} = GravityField.tide_coefficients(zero, @time)
    {:ok, f} = GravityField.tide_coefficients(free, @time)
    assert Map.delete(z, {2, 0}) == Map.delete(f, {2, 0})
    assert_in_delta elem(z[{2, 0}], 0) - elem(f[{2, 0}], 0), -Solid.permanent(), 2.0e-24
    assert GravityField.tide_coefficients(p, @time) == {:ok, z}
    assert p.description.tides.degree == 4
    assert p.description.tides.ocean.sha256 == t[:ocean].description.sha256

    assert {:error, :unexpected_tide_assumption} =
             prepare.(:tide_free, [assume_tide_system: :zero_tide] ++ t)

    assert {:error, {:invalid_tide_body, :moon}} =
             prepare.(:tide_free, put_in(t[:solid][:moon], t[:solid][:sun]))
  end

  test "real geocentric SPK, secular pole and Bulletin A through the force" do
    {base, s, t} = fixture()

    {:ok, p} =
      GravityField.prepare(
        [tides: [coefficient_epoch: @epoch, solid: [step2: false] ++ t[:solid], solid_pole: true]] ++
          base,
        s
      )

    {:ok, sample} = Tides.sample(p.tides, @time)
    {matrix, tt, _, _, _, _} = sample
    {xs, ys} = Arguments.secular_pole(tt)
    {c, b} = Solid.pole({0.138043 - xs, ys - 0.317938})
    expected = Solid.terms(bodies(), @radius, @mu, 0.0, nil) |> Solid.add({2, 1}, c, b)
    {:ok, actual} = GravityField.tide_coefficients(p, @time)

    for {key, {u, v}} <- expected do
      {x, y} = actual[key]
      assert_in_delta x, u, 2.0e-17
      assert_in_delta y, v, 2.0e-17
    end

    alias Orbital.Astro.EarthOrientation.Matrix
    a = K.acceleration(K.prepare(expected, 4, 3, @radius, @mu), Matrix.rotate(matrix, @pos))

    {:ok, d} =
      GravityField.prepare(
        [
          tides:
            [evaluation: :direct] ++
              Keyword.take(t, [:coefficient_epoch, :solid_pole]) ++
              [solid: [step2: false] ++ t[:solid]]
        ] ++ base,
        s
      )

    assert Vector3.norm(
             Vector3.subtract(
               Matrix.rotate(matrix, GravityField.acceleration(d, @time, @pos, nil, nil)),
               a
             )
           ) < 1.0e-18
  end

  test "one day, reversed calls, cold cache and unsupported stencils" do
    {base, s, t} = fixture()
    {:ok, p} = GravityField.prepare([tides: t] ++ base, s)
    {:ok, d} = GravityField.prepare([tides: [evaluation: :direct] ++ t] ++ base, s)
    eval = fn a, time -> GravityField.acceleration(a, time, @pos, nil, nil) end
    times = Enum.map(0..86400//137, &(@time + &1)) ++ [@time + 86400]
    result = Enum.map(times, &eval.(p, &1))

    errors =
      for {time, v} <- Enum.zip(times, result),
          do: {Vector3.norm(Vector3.subtract(v, eval.(d, time))), time - @time}

    assert elem(Enum.max(errors), 0) < 7.0e-18

    Process.delete(Tides)
    assert Enum.map(Enum.reverse(times), &eval.(p, &1)) === Enum.reverse(result)
    assert eval.(p, @time - 1200) == eval.(d, @time - 1200)
    [{_, _, cache, :boundary}] = slots = Process.get(Tides)
    assert :boundary in Map.values(cache)
    assert Enum.any?(Map.values(cache), &is_map/1)
    assert eval.(p, @time - 1200) == eval.(d, @time - 1200)
    assert :erts_debug.same(slots, Process.get(Tides))
    assert {:error, _} = eval.(p, @time - 1201)
    {sun, gm, label} = t[:solid][:sun]
    limited = put_in(t[:solid][:sun], {%{sun | hi: sun.lo + 2000}, gm, label})
    {:ok, q} = GravityField.prepare([tides: limited] ++ base, s)
    assert {_, _, _} = eval.(q, @time)
    assert {:error, {:outside_ephemeris_coverage, 10, 399, _}} = eval.(q, @time + 801)

    assert {:error, {:outside_ephemeris_coverage, 10, 399, _}} =
             GravityField.validate_span(q, @time, @time + 801)

    assert eval.(q, @time + 600) == eval.(d, @time + 600)
  end

  test "interleaving two forces and both layouts reuses four stencils" do
    {base, s, t} = fixture()

    prepare = fn ->
      {:ok, p} = GravityField.prepare([tides: t] ++ base, s)
      p
    end

    forces = [prepare.(), prepare.()]

    run = fn ->
      for p <- forces do
        {GravityField.acceleration(p, @time, @pos, nil, nil),
         GravityField.partials(p, @time, @pos, nil, nil, [])}
      end
    end

    values = run.()
    slots = Process.get(Tides)
    assert length(slots) == 4
    assert Enum.all?(slots, fn {_, _, _, nodes} -> length(nodes) == 6 end)
    assert run.() === values
    assert :erts_debug.same(slots, Process.get(Tides))
    GravityField.acceleration(prepare.(), @time, @pos, nil, nil)
    assert length(Process.get(Tides)) == 4
  end

  test "state gradient at constant epoch includes only the position block" do
    {base, s, t} = fixture()
    opts = [tides: t] ++ base
    {:ok, p} = GravityField.prepare(opts, s)
    {a, h, nil, []} = GravityField.partials(p, @time, @pos, nil, nil, [])

    assert Vector3.norm(Vector3.subtract(a, GravityField.acceleration(p, @time, @pos, nil, nil))) <
             1.0e-24

    for j <- 0..2 do
      [lo, hi] =
        for dx <- [-0.01, 0.01],
            do:
              GravityField.acceleration(p, @time, put_elem(@pos, j, elem(@pos, j) + dx), nil, nil)

      diff = Vector3.scale(Vector3.subtract(hi, lo), 50)
      for i <- 0..2, do: assert_in_delta(elem(diff, i), elem(h, 3 * i + j), 1.0e-22)
    end

    assert {:ok, %{trajectory: %{assumptions: %{partials: [:analytic]}}}} =
             Numerical.propagate_variational(s, [{GravityField, opts}], {Numerical.RK4, []}, [])
  end

  unless File.exists?("native/gravity_field/target/release/liborbital_gravity_field.so") do
    @tag skip: "build native/gravity_field first"
  end

  @tag :integration
  test "native packed derivative channels agree with the Elixir kernel" do
    alias GravityField.Native

    unless Native.available?(),
      do:
        assert(:ok == Native.load("native/gravity_field/target/release/liborbital_gravity_field"))

    {base, s, t} = fixture()

    # Exercise a rectangular truncation as well as the small full triangle.
    {:ok, ocean} =
      TideTable.parse(@sample <> "255.555 M2 30 12 0.1 0.2 0.3 0.4", :ocean,
        degree: 30,
        order: 12,
        unit: 1.0e-11
      )

    for mode <- [:direct, :interpolated], t <- [t, [coefficient_epoch: @epoch, ocean: ocean]] do
      opts = [tides: [evaluation: mode] ++ t] ++ base
      {:ok, p} = GravityField.prepare(opts, s)
      {:ok, q} = GravityField.prepare([backend: :native] ++ opts, s)

      for time <- [@time, @time + 189.2, @time + 1.5, @time + 86400] do
        {a, h, nil, []} = GravityField.partials(q, time, @pos, nil, nil, [])
        {b, j, nil, []} = GravityField.partials(p, time, @pos, nil, nil, [])
        assert error(Tuple.to_list(a), Tuple.to_list(b)) < 1.0e-24
        assert error(Tuple.to_list(h), Tuple.to_list(j)) < 1.0e-27

        assert Vector3.norm(
                 Vector3.subtract(a, GravityField.acceleration(q, time, @pos, nil, nil))
               ) < 1.0e-24
      end

      assert {:error, {:invalid_state, :position_km}} =
               Native.acceleration(%{acceleration: {<<>>, 4, 2, @radius}}, @pos)
    end
  end
end
