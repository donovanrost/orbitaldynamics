defmodule Orbital.MissionReference.ContactPlanTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Scheduling.ContactPlan
  alias Orbital.MissionReference.{TransceiverStudy, Attitude.Reference}

  test "the capture queue cannot silently omit recorder flows" do
    alias Orbital.MissionReference.ImagingStudy
    {m, s} = ImagingStudy.inputs!(1, 2)
    opts = ImagingStudy.options(m)
    recorder = ["resources", "assets", "demo-1", Access.at(1), "configuration"]

    external = %{
      "contact_id" => "pass",
      "starts_at_s" => m["epoch_s"],
      "ends_at_s" => m["epoch_s"] + 60,
      "rate_bit_s" => 100,
      "efficiency" => 1,
      "source" => "External allocation"
    }

    for {path, value, reason} <- [
          {recorder ++ ["downlink_contacts"], [external], ~r/joint_external_contacts/},
          {recorder ++ ["phase_data_rate_bit_s"], %{"hold" => 1}, ~r/joint_background_flow/},
          {~w(path_constraints assets demo-1 modes standby data_rate_bit_s), 1,
           ~r/joint_background_flow/},
          {~w(contact_plan demands demo-1 direction), "receive",
           ~r/joint_playback_requires_storage_transmit/},
          {~w(contact_plan demands demo-1 from_storage), false,
           ~r/joint_playback_requires_storage_transmit/},
          {~w(contact_plan demands demo-1 deliver_within_s), 0, ~r/positive integer/},
          {~w(contact_plan captures priorities), %{}, ~r/joint_capture_identity/}
        ] do
      assert_raise ArgumentError, reason, fn ->
        Reference.run!(m, put_in(s, path, value), opts)
      end
    end

    fractional =
      put_in(m, ["assets", Access.at(0), "payloads", "imaging", "compression_ratio"], 7)

    assert_raise ArgumentError, ~r/joint_frame_bits/, fn ->
      Reference.run!(fractional, s, opts)
    end

    duplicate =
      update_in(s, ~w(resources assets demo-1), fn [_, r] = models ->
        [Map.put(r, "id", "extra") | models]
      end)

    assert_raise ArgumentError, ~r/joint_one_recorder_required/, fn ->
      Reference.run!(m, duplicate, opts)
    end
  end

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
