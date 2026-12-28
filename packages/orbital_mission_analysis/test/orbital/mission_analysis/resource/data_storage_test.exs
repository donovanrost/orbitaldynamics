defmodule Orbital.MissionAnalysis.Resource.DataStorageTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.DataStorage, as: Recorder

  defp interval(a, b),
    do: %{
      "contact_id" => "pass",
      "starts_at_s" => a,
      "ends_at_s" => b,
      "source" => "declared test allocation",
      "rate_bit_s" => 16,
      "efficiency" => 0.5
    }

  defp session(overrides) do
    {:ok, s, _} =
      Recorder.prepare(
        nil,
        nil,
        Map.merge(
          %{
            "capacity_bit" => 20,
            "initial_bit" => 8,
            "max_write_bit_s" => 6,
            "max_read_bit_s" => 4,
            "downlink_contacts" => [interval(2.5, 5), interval(5, 20)]
          },
          overrides
        )
      )

    s
  end

  defp step(s, state, t, dt, rate, cap) do
    {:ok, state, result} =
      Recorder.step(
        state,
        %{
          mode: %{"parameters" => %{"data_rate_bit_s" => rate, "downlink_rate_cap_bit_s" => cap}},
          phase: "activity",
          epoch_s: t
        },
        dt,
        s
      )

    {state, result}
  end

  test "compact refusals match simultaneous recorder checks for the whole activity mode" do
    for {overrides, rate, delivery, rule} <- [
          {%{"phase_data_rate_bit_s" => %{"activity" => 1}}, 6, 0, "data_storage_write_rate"},
          {%{"initial_bit" => 20}, 1, 0, "data_storage_capacity"},
          {%{"initial_bit" => 0}, 0, 1, "data_storage_delivery"}
        ] do
      s = session(Map.put(overrides, "downlink_contacts", []))
      params = %{"data_rate_bit_s" => rate, "delivery_rate_bit_s" => delivery}
      assert %{"rule_id" => ^rule} = Recorder.refusal(s, %{"service" => params}, "service")
      input = %{mode: %{"parameters" => params}, phase: "activity", epoch_s: 1}
      {:ok, _, result} = Recorder.step(Recorder.initial(s), input, 2, s)
      assert Enum.any?(result.checks, &(&1.id == rule and &1.status == :violated))
    end
  end

  test "an available drain, prior generation or an exact write limit needs replay" do
    s = session(%{"initial_bit" => 20})
    mode = %{"data_rate_bit_s" => 4, "downlink_rate_cap_bit_s" => 4}
    refute Recorder.refusal(s, %{"image" => mode}, "image")
    {state, result} = step(s, Recorder.initial(s), 2.5, 1, 4, 4)
    assert state["stored_bit"] == 20
    assert Enum.all?(result.checks, &(&1.status == :supported))

    modes = %{"image" => mode, "send" => %{"data_rate_bit_s" => 0, "delivery_rate_bit_s" => 4}}
    refute Recorder.refusal(%{s | contacts: {}}, modes, "image")
    refute Recorder.refusal(%{s | initial: 0}, modes, "send")
    refute Recorder.refusal(s, %{"image" => %{"data_rate_bit_s" => 6}}, "image")
    refute Recorder.refusal(s, %{"image" => %{"data_rate_bit_s" => :null}}, "image")
  end

  test "required playback owns the read port, including simultaneous writes" do
    s = session(%{})

    play = fn rate, dt ->
      Recorder.step(
        Recorder.initial(s),
        %{
          mode: %{"parameters" => %{"data_rate_bit_s" => 2, "delivery_rate_bit_s" => rate}},
          phase: "activity",
          epoch_s: 5
        },
        dt,
        s
      )
    end

    {:ok, state, r} = play.(4, 4)
    assert Enum.all?(r.checks, &(&1.status == :supported))
    assert state["stored_bit"] == 0
    assert state["delivered_bit"] == 16
    assert state["downlinked_bit"] == 0
    assert r.metrics["preempted_downlink_bit"] == 32
    {after_step, _} = step(s, state, 9, 1, 3, 3)
    assert after_step["delivered_bit"] == 16
    assert after_step["downlinked_bit"] == 3

    for {rate, dt, id} <- [{5, 1, "data_storage_read_rate"}, {4, 5, "data_storage_delivery"}] do
      {:ok, _, result} = play.(rate, dt)
      assert Enum.any?(result.checks, &(&1.id == id and &1.status == :violated))
    end
  end

  test "capacity, input bandwidth and reserve produce independent signed margins" do
    s = session(%{"reserve_bit" => 3})
    {state, r} = step(s, Recorder.initial(s), 1, 2.5, 8, 0)
    assert state["stored_bit"] == 20
    assert {state["written_bit"], state["lost_bit"]} == {12, 8}
    assert {r.metrics["overflow_bit"], r.metrics["write_rate_excess_bit"]} == {3, 5}

    assert Map.new(r.checks, &{&1.id, &1.margin}) == %{
             "data_storage_reserve" => -3,
             "data_storage_capacity" => -3,
             "data_storage_write_rate" => -2
           }

    {state, r} = step(s, state, 5, 10, 1, 8)
    assert r.metrics["contact_id"] == "pass"
    assert r.metrics["downlink_rate_bit_s"] == 4

    assert {state["stored_bit"], state["downlinked_bit"], state["unused_downlink_bit"]} ==
             {0, 30, 10}
  end

  test "a small write to a large full recorder still violates capacity" do
    s = session(%{"capacity_bit" => 1.0e15, "initial_bit" => 1.0e15})
    {state, result} = step(s, Recorder.initial(s), 0, 0.01, 1, 0)
    assert state["lost_bit"] == 0.01
    assert state["written_bit"] == 0
    assert hd(result.checks).margin == -0.01
  end

  test "half-open service boundaries, mode gating, missing generation and conflicting allocations" do
    s = session(%{})
    assert Recorder.boundaries(s) == [2.5, 5, 20]

    for {epoch, tx, id, rate} <- [
          {2.49, 4, :null, 0},
          {2.5, 0, "pass", 0},
          {5, 1, "pass", 1},
          {20, 4, :null, 0}
        ] do
      {_, r} = step(s, Recorder.initial(s), epoch, 0.1, 0, tx)
      assert {r.metrics["contact_id"], r.metrics["downlink_rate_bit_s"]} == {id, rate}
    end

    {_, r} = step(s, Recorder.initial(s), 0, 1, nil, 0)
    assert hd(r.checks).status == :unknown

    assert_raise ArgumentError, ~r/overlapping/, fn ->
      session(%{"downlink_contacts" => [interval(1, 4), interval(3, 5)]})
    end
  end

  test "seeded variable-rate histories conserve generated and retained data under subdivision" do
    :rand.seed(:exsss, {77, 2, 81})
    s = session(%{"downlink_contacts" => [interval(0, 10000)]})

    Enum.reduce(1..300, Recorder.initial(s), fn epoch, before ->
      rate = :rand.uniform() * 10
      tx = :rand.uniform() * 8
      {after_step, r} = step(s, before, epoch, 1, rate, tx)
      {half, _} = step(s, before, epoch, 0.5, rate, tx)
      {split, r2} = step(s, half, epoch + 0.5, 0.5, rate, tx)
      assert Enum.map(r.checks, & &1.status) == Enum.map(r2.checks, & &1.status)
      for {key, v} <- after_step, do: assert_in_delta(v, split[key], 1.0e-9)

      assert_in_delta 8 + after_step["written_bit"],
                      after_step["stored_bit"] + after_step["downlinked_bit"],
                      1.0e-9

      assert_in_delta after_step["generated_bit"],
                      after_step["written_bit"] + after_step["lost_bit"],
                      1.0e-9

      after_step
    end)
  end
end
