defmodule Orbital.Astro.ForceModels.GravityFieldTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, EarthOrientation.Timeline}
  alias Orbital.Astro.ForceModels.GravityField
  alias GravityField.Coefficients
  alias Orbital.Astro.Propagators.Numerical
  alias Numerical.Gravity
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Vector3}

  @header "product_type gravity_field\r\nmodelname reference\r\nearth_gravity_constant 3.986004415D+14\r\nradius 6378136.3\r\nmax_degree 2\r\nend_of_head\r\n"
  @nga [
    format: :nga,
    modelname: "example",
    mu_km3_s2: 398_600.4415,
    radius_km: 6378.1363,
    tide_system: :zero_tide,
    degree: 2,
    order: 0
  ]

  @tag :tmp_dir
  test "streaming truncation preserves exact-byte identity", %{tmp_dir: tmp} do
    bytes =
      String.duplicate("ignored preamble\r\n", 4000) <> @header <> "gfc 0 0 1 0\r\ngfc 2 2 3 4"

    file = Path.join(tmp, "field.gfc")
    File.write!(file, bytes)
    assert {:ok, f} = Coefficients.load(file, degree: 0)
    assert {:ok, ^f} = Coefficients.parse(bytes, degree: 0)
    assert f.description.sha256 == Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)
    assert f.description.available_order == 2
    assert f.description.tide_system == :unknown
    assert f.terms == %{{0, 0} => {1.0, 0.0}}

    for tag <- ~w(gfct trnd dot asin acos) do
      assert {:error, :time_variable_gravity} =
               Coefficients.parse(bytes <> "\n#{tag} 2 2", degree: 0)
    end

    assert {:error, :unsupported_gravity_normalization} =
             Coefficients.parse(
               String.replace(bytes, "end_of_head", "norm unnormalized\nend_of_head"),
               degree: 0
             )
  end

  test "ICGEM accepts an omitted geocentric first degree and rejects partial first degrees" do
    bytes = @header <> "gfc 0 0 1d0 0d0\ngfc 2 0 -0.48d-3 0"
    assert {:ok, field} = Coefficients.parse(bytes, degree: 2, order: 0)
    assert field.terms[{1, 0}] == {0.0, 0.0}

    assert {:error, {:missing_coefficient, 1, 0}} =
             Coefficients.parse(bytes <> "\ngfc 1 1 1e-7 0", degree: 2, order: 0)
  end

  test "NGA needs explicit metadata and complete retained degree-two terms" do
    bytes = "2 0 -4.8D-4 0.0 0 0\n2 1 1.0D-6 0.0 0 0"
    assert {:ok, f} = Coefficients.parse(bytes, @nga)
    assert f.terms[{0, 0}] == {1.0, 0.0}
    assert f.terms[{1, 0}] == {0.0, 0.0}

    assert {:error, {:missing_coefficient, 2, 2}} =
             Coefficients.parse(bytes, Keyword.put(@nga, :order, 2))

    assert {:error, :invalid_gravity_metadata} =
             Coefficients.parse(bytes, Keyword.delete(@nga, :radius_km))

    assert {:error, {:duplicate_coefficient, 2, 0}} =
             Coefficients.parse(bytes <> "\n2 0 0 0", @nga)

    assert {:error, :invalid_gravity_options} = Coefficients.parse(bytes, degree: 361)
  end

  defp scenario do
    epoch = Epoch.new!(10000, :tai)
    r = {6800.0, 1050.0, -720.0}
    state = StateVector.new!(r, {0.0, 7.6, 0.8}, epoch, Frame.earth_inertial_j2000())

    Scenario.new!(:orbit, Spacecraft.new!(:sat, 100.0), state,
      duration_s: 60.0,
      output_step_s: 30.0
    )
  end

  test "zonal truncation agrees with the closed form including its isolated perturbation" do
    s = scenario()
    j2 = 0.00108262668
    {:ok, f} = Coefficients.parse("2 0 #{-j2 / :math.sqrt(5)} 0", @nga)
    opts = [field: f, body_frame: {:uniform_rotation, s.initial_state.epoch, 0.0, 0.0}]
    {:ok, p} = GravityField.prepare(opts, s)
    r = s.initial_state.position_km
    scale = Gravity.zonal_j2(@nga[:mu_km3_s2], @nga[:radius_km], j2)
    {ref, g, nil, []} = Gravity.partials(scale, 0, r, nil, nil, [])
    {a, h, nil, []} = GravityField.partials(p, 0, r, nil, nil, [])
    assert Vector3.norm(Vector3.subtract(a, ref)) < 1.0e-17
    Enum.zip_with(Tuple.to_list(g), Tuple.to_list(h), fn u, v -> assert abs(u - v) < 1.0e-20 end)

    {:ok, pert} =
      GravityField.prepare(
        Keyword.put(opts, :field, %{f | terms: Map.delete(f.terms, {0, 0})}),
        s
      )

    predicted = GravityField.acceleration(pert, 0, r, nil, nil)
    expected = Gravity.components(r, @nga[:mu_km3_s2], @nga[:radius_km], j2).j2_acceleration_km_s2
    assert Vector3.norm(Vector3.subtract(predicted, expected)) < 1.0e-19
  end

  test "reused tables bind continuations to retained coefficient values and orientation" do
    s = scenario()
    {:ok, source} = Coefficients.parse("2 0 -4.8e-4 0", @nga)

    build = fn src ->
      {:ok, field} = GravityField.prepare_field(src, outputs: :acceleration)
      field
    end

    run = fn field, angle, work, opts ->
      spec =
        {GravityField,
         [field: field, body_frame: {:uniform_rotation, s.initial_state.epoch, angle, 0.0}]}

      config = %{scenario: s, integrator: {Numerical.DOP853, []}, forces: [spec]}
      Numerical.propagate_many(Numerical.descriptor(s), [config], [s.initial_state], [work], opts)
    end

    field = build.(source)
    assert {:ok, [{:ok, first}]} = run.(field, 0.0, {0, 0, 0, 2}, [])
    resume = [checkpoints: %{0 => first.checkpoint}]
    rebound = :erlang.binary_to_term(:erlang.term_to_binary(build.(source)), [:safe])
    assert field == rebound
    assert {:ok, [{:ok, tail}]} = run.(rebound, 0.0, {0, 0, 2, 1}, resume)
    assert {:ok, [{:ok, original}]} = run.(source, 0.0, {0, 0, 0, 3}, [])
    assert first.states ++ tail.states == original.states
    edited = build.(%{source | terms: Map.put(source.terms, {2, 0}, {0.0, 0.0})})

    for {candidate, angle} <- [{edited, 0.0}, {field, 0.1}] do
      assert {:ok, [{:error, :checkpoint_mismatch, nil}]} =
               run.(candidate, angle, {0, 0, 2, 1}, resume)
    end

    assert {:ok, [{:error, :gravity_layout_mismatch, nil}]} =
             run.(field, 0.0, {0, 0, 0, 1}, outputs: [:state, :stm])
  end

  test "both solvers propagate timeline failures per item, with and without STM" do
    s = scenario()
    epoch = s.initial_state.epoch
    {:ok, t} = Timeline.prepare(:nominal, epoch, %{epoch | seconds_since_j2000: 10060})
    {:ok, f} = Coefficients.parse("2 0 -4.8e-4 0", @nga)
    forces = [{GravityField, [field: f, body_frame: {:iers, t}]}]
    late = %{s.initial_state | epoch: %{epoch | seconds_since_j2000: 10050}}

    for mod <- [Numerical.RK4, Numerical.DOP853], stm <- [false, true] do
      solver = {mod, [max_step_s: 10.0]}
      bad = %{s | initial_state: late}

      result =
        if stm,
          do: Numerical.propagate_variational(bad, forces, solver, []),
          else: Numerical.propagate(bad, forces, solver)

      assert {:error, {:unsupported_time, :outside_cip_table}} = result
      config = %{scenario: s, forces: forces, integrator: solver}
      opts = if stm, do: [outputs: [:state, :stm]], else: []

      assert {:ok, [{:ok, _}, {:error, {:unsupported_time, :outside_cip_table}, _}]} =
               Numerical.propagate_many(
                 Numerical.descriptor(s),
                 [config],
                 [s.initial_state, late],
                 [{0, 0, 0, 3}, {1, 0, 0, 3}],
                 opts
               )
    end
  end
end
