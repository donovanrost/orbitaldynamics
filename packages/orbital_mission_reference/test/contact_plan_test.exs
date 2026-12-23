defmodule Orbital.MissionReference.ContactPlanTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Scheduling.ContactPlan
  alias Orbital.MissionReference.{TransceiverStudy, Attitude.Reference}

  test "malformed scopes cannot silently bypass the lane or session rules" do
    {m, s} = TransceiverStudy.inputs!(1, 2)
    opts = TransceiverStudy.options(m)

    for {path, value, reason} <- [
          {["retry_step_s"], 0, ~r/positive integer/},
          {["max_retries"], -1, ~r/nonnegative/},
          {~w(assets demo-1 links), 2, ~r/only one simultaneous/},
          {~w(terminals site-0 antennas), 0, ~r/positive integer/},
          {~w(demands request-1 members), ["request-2"], ~r/exactly one/},
          {~w(demands request-2 priority), 99, ~r/inconsistent RF member/},
          {~w(demands request-1 max_session_s), 1, ~r/invalid bounds/},
          {~w(demands request-1 min_gap_s), -1, ~r/nonnegative/},
          {~w(demands request-1 period_s), 0, ~r/positive integer/},
          {~w(demands request-1 assets), ["unknown"], ~r/invalid bounds/},
          {~w(demands request-1 from_storage), true, ~r/inconsistent RF member/}
        ] do
      bad = put_in(s, ["contact_plan" | path], value)
      assert_raise ArgumentError, reason, fn -> Reference.run!(m, bad, opts) end
    end

    assert_raise ArgumentError, ~r/require a contact_plan/, fn ->
      Reference.run!(m, Map.delete(s, "contact_plan"), opts)
    end

    assert_raise ArgumentError, ~r/cannot mix RF/, fn ->
      ContactPlan.validate!(s["contact_plan"], [], [%{model: String}], nil, nil)
    end

    assert_raise ArgumentError, ~r/command_delivery/, fn ->
      ContactPlan.validate!(s["contact_plan"], [], [], nil, %{command_delivery: %{}})
    end
  end
end
