defmodule Orbital.Attitude.AgilityTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.AgilityCases
  alias Orbital.Attitude.Motion.Agility

  test "ordered facets, signed limits, wheel ties and declared equality" do
    axes = [
      {1, 1, 0},
      {1, 1.0000000000000002, 0},
      {1, 0.9999999999999999, 0},
      {-1, -1, 0},
      {0, -0.0, 1}
    ]

    rows = {:rows, [{1, 0, 0}, {1, 0, 0}, {0, 0, 1}]}

    model = %{
      regions: [{{1, 0, 0}, rows}, {{0, 1, 0}, {:rows, [{2, 0, 0}, {0, 1, 0}, {0, 0, 1}]}}],
      caps: [
        {2.0, 1.0, 3.0, "wheel_momentum:1", "motor_torque:1"},
        {2.0, 2.0, 3.0, "wheel_momentum:2", "motor_torque:2"},
        {4.0, 4.0, 5.0, "wheel_momentum:3", "motor_torque:3"}
      ]
    }

    expected = [
      {2.0, 3.0, "wheel_momentum:1", "motor_torque:1"},
      {1.0, 1.5, "wheel_momentum:1", "motor_torque:1"},
      {2.0, 3.0, "wheel_momentum:1", "motor_torque:1"},
      {1.0, 3.0, "wheel_momentum:1", "motor_torque:1"},
      {4, 5, "declared_rate_cap", "declared_accel_cap"}
    ]

    assert Agility.limits_for_axes(model, axes, 4, 5) === expected
    assert Enum.map(axes, &Agility.limits_for_axis(model, &1, 4, 5)) === expected
  end

  test "the rounded running limit can bind again on identical rows" do
    model = %{
      regions: {:rows, [{25, 0, 0}, {25, 0, 0}]},
      caps: [
        {7.0, 7.0, 7.0, "wheel_momentum:1", "motor_torque:1"},
        {7.0, 7.0, 7.0, "wheel_momentum:2", "motor_torque:2"}
      ]
    }

    expected = {0.28, 0.28, "wheel_momentum:2", "motor_torque:2"}
    assert Agility.limits_for_axis(model, {1, 0, 0}, 1, 1) === expected
    assert Agility.limits_for_axes(model, [{1, 0, 0}], 1, 1) === [expected]
  end

  test "large integer inputs, zero motors, and overflow keep scalar semantics" do
    m = AgilityCases.model(:triad)
    axes = [{Integer.pow(2, 80), 0, 0}, {0, 0, 0}]

    assert Agility.limits_for_axes(m, axes, 4, 1) ===
             Enum.map(axes, &Agility.limits_for_axis(m, &1, 4, 1))

    assert Agility.limits_for_axes(m, [], 4, 1) == []
    zero = Agility.new(%{m.hardware | motor: {0, 1, 1}})

    assert [{4, +0.0, _, "motor_torque:1"}, {4, 1, _, _}] =
             Agility.limits_for_axes(zero, [{1, 0, 0}, {0, 0, 0}], 4, 1)

    assert_raise ArithmeticError, fn -> Agility.limits_for_axes(m, [{1.0e308, 0, 0}], 4, 1) end

    assert_raise ArgumentError, fn ->
      Agility.limits_for_axes(%{m | regions: {:rows, []}}, [{1, 0, 0}], 4, 1)
    end
  end

  test "the strict null capacity boundary is rejected before evaluation" do
    h = AgilityCases.model(:triad).hardware
    axes = h.axes ++ [{1, 0, 0}]
    capacity = {1, 1, 1, 1}
    allocator = Orbital.Attitude.Motion.Allocation.prepare(axes, capacity, "pseudoinverse")

    for b <- [1.0, 1.1] do
      assert_raise ArgumentError, ~r/initial null momentum/, fn ->
        Agility.new(%{
          h
          | axes: axes,
            capacity: capacity,
            motor: capacity,
            allocator: allocator,
            momentum_headroom_fraction: 0,
            initial: {b, 0, 0, -b}
        })
      end
    end
  end

  # Complete pre-batch terms, including trigonometric results specific to this math profile.
  @tag :integration
  @tag skip:
         :os.type() != {:unix, :darwin} or
           not String.starts_with?(
             to_string(:erlang.system_info(:system_architecture)),
             "aarch64"
           )
  test "frozen detours, refusal and stored-momentum transition on the baseline profile" do
    for {law, stored, gap, expected} <- [
          {:triad, 0, 150, "3B584134546E2008765D0CCBB70709591A2FD0C2E00336F8A20F522A664F2D65"},
          {:pinv, 0, 150, "C366D2FCFE093D9C0CFC7D05F26FB348E42DAFCBF346E13F95806AB568F5E82D"},
          {:minimax, 0, 150, "05C6BB4018BDAFC5CA1ED7B793423348BC616434DD7D4F6AB05FA17A75A1A72F"},
          {:minimax, 0, 30, "7C1A25E60205BBAB96FCA4B2EF6B39225729E4C46E0D9982F76409780E7FD015"},
          {:pinv, 0.01, 150, "D734891FFB274D8DB7E684876476252A5BB56054F64294B19E9E2B73F2933614"}
        ] do
      result = AgilityCases.plan(AgilityCases.model(law, stored), gap)

      assert Base.encode16(
               :crypto.hash(:sha256, :erlang.term_to_binary(result, [:deterministic]))
             ) == expected
    end
  end
end
