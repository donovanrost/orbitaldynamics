defmodule Orbital.Astro.ForceModels.SolarPressureTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.Environment.{AnalyticSun, Shadow}
  alias Orbital.Astro.ForceModels.{SolarRadiationPressure, ThirdBody, Force}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Astro.Scenario
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Vector3}
  @r {0.0, 0.0, 0.0}
  @sun {149_597_870.7, 0, 0}
  @source_angle :math.asin(695_700 / 149_597_870.7)

  # Specify foreground disc centres in azimuthal-equidistant coordinates
  # measured in apparent solar radii.
  defp sphere(x, y, size, dist) do
    d = :math.sqrt(x * x + y * y)
    angle = d * @source_angle
    lateral = if d == 0, do: 0.0, else: dist * :math.sin(angle) / d
    {{dist * :math.cos(angle), lateral * x, lateral * y}, dist * :math.sin(size * @source_angle)}
  end

  # Independent vertical-slice midpoint quadrature of the covered union.
  defp oracle(discs) do
    n = 12000

    area =
      Enum.reduce(0..(n - 1), 0.0, fn i, sum ->
        x = -1 + (i + 0.5) * 2 / n
        h = :math.sqrt(1 - x * x)

        intervals =
          for {u, v, r} <- discs,
              abs(x - u) < r,
              w = :math.sqrt(r * r - (x - u) * (x - u)),
              lo = max(-h, v - w),
              hi = min(h, v + w),
              hi > lo,
              do: {lo, hi}

        {height, _} =
          Enum.reduce(Enum.sort(intervals), {0.0, -h}, fn {lo, hi}, {total, cut} ->
            {total + max(0.0, hi - max(cut, lo)), max(cut, hi)}
          end)

        sum + height * 2 / n
      end)

    max(0.0, 1 - area / :math.pi())
  end

  test "apparent-disc union agrees with quadrature and its gradient with perturbations" do
    for discs <- [
          [{3, 0, 1}],
          [{0, 0, 1.2}],
          [{0, 0, 0.8}],
          [{0, 0, 1}],
          [{0.9, 0.2, 1}],
          [{1.999, 0, 1}],
          [{0.2, 0.3, 0.8}, {-0.3, 0.4, 0.7}],
          [{0.3, 0.0, 0.8}, {0.3, 0.0, 0.8}],
          [{-0.7, 0.0, 0.4}, {0.7, 0.0, 0.4}]
        ] do
      bodies =
        for {{x, y, size}, i} <- Enum.with_index(discs),
            do: sphere(x, y, size, 380_000 + i * 50000)

      {nu, g} = Shadow.lighting(@r, @sun, bodies, true)
      assert_in_delta nu, oracle(discs), 2.0e-6

      if discs != [{0, 0, 1}] and length(Enum.uniq(discs)) == length(discs) do
        for j <- 0..2 do
          h = 0.01
          {plus, _} = Shadow.lighting(put_elem(@r, j, h), @sun, bodies)
          {minus, _} = Shadow.lighting(put_elem(@r, j, -h), @sun, bodies)
          assert_in_delta elem(g, j), (plus - minus) / (2 * h), 2.0e-8
        end
      end
    end
  end

  test "ordinary tangencies approach a common first derivative and annular contacts stay distinct" do
    for separation <- [1.8, 0.2] do
      for dx <- [-1.0e-6, 0.0, 1.0e-6] do
        b = sphere(separation + dx, 0, 0.8, 380_000)
        {nu, g} = Shadow.lighting(@r, @sun, [b], true)
        {at, base} = Shadow.lighting(@r, @sun, [sphere(separation, 0, 0.8, 380_000)], true)
        assert abs(nu - at) < 1.0e-8
        assert Vector3.norm(Vector3.subtract(g, base)) < 2.0e-6
      end
    end

    {:ok, {outer, inner, annular}} = Shadow.contact_margins(@r, @sun, sphere(0, 0, 0.8, 380_000))
    assert outer < 0 and inner > 0 and annular < 0
  end

  defp scenario(cr) do
    t = Epoch.new!(827_280_000, :tdb)

    craft =
      Spacecraft.new!(:sat, 100,
        solar_radiation_pressure_area_m2: 10,
        solar_radiation_pressure_coefficient: cr
      )

    s = AnalyticSun.position(%AnalyticSun{}, t.seconds_since_j2000)
    u = Vector3.scale(s, 1 / Vector3.norm(s))
    cross = Vector3.cross(u, {0, 0, 1})

    p =
      Vector3.add(Vector3.scale(u, -7000), Vector3.scale(cross, 6378.1363 / Vector3.norm(cross)))

    v = Vector3.scale(cross, -6.0 / Vector3.norm(cross))

    Scenario.new!(:srp, craft, StateVector.new!(p, v, t, Frame.earth_inertial_j2000()),
      duration_s: 30,
      output_step_s: 30
    )
  end

  test "the scalar and variational stage query a shared Sun once each" do
    s = scenario(1.3)

    {:ok, forces} =
      Force.prepare_all(
        [
          {SolarRadiationPressure, []},
          {ThirdBody, [{%AnalyticSun{}, 132_712_440_041.27942, "DE440"}]}
        ],
        s
      )

    t = s.initial_state.epoch.seconds_since_j2000
    r = s.initial_state.position_km
    v = s.initial_state.velocity_km_s
    plain = Force.compile(forces)
    {:ok, tangent, _} = Numerical.Variational.compile(forces, [], :analytic)
    {rs, vs} = Numerical.Variational.initial(0)
    mfa = {AnalyticSun, :position, 2}
    :erlang.trace_pattern(mfa, true, [:call_count])

    try do
      a = plain.(t, r, v)
      assert {:call_count, 1} = :erlang.trace_info(mfa, :call_count)
      assert [^a | _] = tangent.(t, [r | rs], [v | vs])
      assert {:call_count, 2} = :erlang.trace_info(mfa, :call_count)
    after
      :erlang.trace_pattern(mfa, false, [:call_count])
    end
  end

  test "resumed fleet propagation preserves automatic contact state" do
    s = %{scenario(1.3) | output_step_s: 2}
    forces = [{Numerical.Gravity, []}, {SolarRadiationPressure, []}]
    integrator = {Numerical.DOP853, []}
    row = %{scenario: s, forces: forces, integrator: integrator}
    desc = Numerical.descriptor(s)
    {:ok, scalar} = Numerical.propagate(s, forces, integrator)

    run = fn first, count, opts ->
      Numerical.propagate_many(desc, [row], [s.initial_state], [{0, 0, first, count}], opts)
    end

    {:ok, [{:ok, left}]} = run.(0, 4, [])
    assert is_list(left.checkpoint.cursor.switch_values)

    {:ok, [{:ok, right}]} =
      run.(4, length(scalar.states) - 4, checkpoints: %{0 => left.checkpoint})

    assert left.states ++ right.states === scalar.states
  end

  test "Cartesian and reflectivity columns across a penumbra crossing, including zero Cr" do
    solver = {Numerical.DOP853, [max_step_s: 0.25, rel: 1.0e-14, abs_position_km: 1.0e-11]}
    forces = [{Numerical.Gravity, []}, {SolarRadiationPressure, []}]

    finish = fn s ->
      {:ok, tr} = Numerical.propagate(s, forces, solver)
      state = List.last(tr.states)
      Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s)
    end

    for cr <- [0.0, 1.3] do
      s = scenario(cr)

      {:ok, out} =
        Numerical.propagate_variational(s, forces, solver,
          parameters: [{:force, 1, :solar_radiation_pressure_coefficient}]
        )

      mat = List.last(out.stm)

      for j <- [0, 1, 2, 6] do
        perturb = fn h ->
          if j == 6 do
            %{s | spacecraft: %{s.spacecraft | solar_radiation_pressure_coefficient: cr + h}}
          else
            r = s.initial_state.position_km
            %{s | initial_state: %{s.initial_state | position_km: put_elem(r, j, elem(r, j) + h)}}
          end
        end

        difference = fn h ->
          {lo, span} = if cr == 0 and j == 6, do: {0.0, h}, else: {-h, 2 * h}
          Enum.zip_with(finish.(perturb.(h)), finish.(perturb.(lo)), &((&1 - &2) / span))
        end

        h = if j == 6, do: 0.2, else: 0.02
        factor = if cr == 0 and j == 6, do: 2, else: 4

        for {{fine, coarse}, i} <- Enum.with_index(Enum.zip(difference.(h / 2), difference.(h))) do
          fd = (factor * fine - coarse) / (factor - 1)
          assert_in_delta Enum.at(mat, 7 * i + j), fd, if(i < 3, do: 5.0e-8, else: 5.0e-11)
        end
      end
    end
  end
end
