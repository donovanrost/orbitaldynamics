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

    assert Enum.map(axes, &Agility.limits_for_axis(model, &1, 4, 5)) === expected
  end

  # Complete pre-batch terms, including trigonometric results specific to this math profile.
  @tag :integration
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
