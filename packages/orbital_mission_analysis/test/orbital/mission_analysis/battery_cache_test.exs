defmodule Orbital.MissionAnalysis.BatteryCacheTest do
  use ExUnit.Case, async: true

  alias Orbital.MissionAnalysis.Resource.{Battery, BatteryCache}

  @segment %{start: 0.0, stop: 10, mode: :tracking, replay_identity: {:activity, "site"}}

  test "a prefix preserves exact epochs, phase identity and edges but excludes the new tail" do
    prefix = fn segment, edges, tail ->
      BatteryCache.prefix(
        %{id: "asset"},
        %{id: "battery", initial: 5},
        [segment, tail],
        edges,
        1,
        1
      )
    end

    saved = prefix.(@segment, [5], :old_return)
    assert saved === prefix.(@segment, [5], :new_acquisition)
    refute saved === prefix.(%{@segment | start: -0.0}, [5], :old_return)
    refute saved === prefix.(%{@segment | stop: 10.0}, [5], :old_return)
    refute saved === prefix.(@segment, [5.0], :old_return)

    refute saved ===
             prefix.(%{@segment | replay_identity: {:activity, "other"}}, [5], :old_return)
  end

  test "a reused transfer at the reserve boundary agrees with fresh sampling" do
    session = %Battery.Session{
      generation_module: nil,
      generation_session: nil,
      configuration: %{"capacity_wh" => 5.0, "initial_wh" => 5.0}
    }

    sample = fn s, step, calls ->
      delta = if s.mode == :tracking, do: -3.999999999, else: -4.5
      {{delta, delta, s.stop, 5.0 + delta, 5.0 + delta, s.stop}, [step | calls]}
    end

    run = fn known, s, steps, edges ->
      BatteryCache.transfers([s], steps, edges, 10, known, [], sample)
    end

    {fresh, {known, [1, 2]}} = run.(%{}, @segment, [2, 1], [5])
    assert {^fresh, {^known, []}} = run.(known, @segment, [2, 1], [5])
    phase = %{"starts_at_s" => 0.0, "ends_at_s" => 10, :transfers => hd(fresh)}
    {low, _, _, _} = Battery.reserve_bound(session, [phase], [], 0.0)
    assert low > 1.0 and low < 1.00000001

    for {s, steps, edges} <- [
          {%{@segment | mode: :slew}, [2, 1], [5]},
          {%{@segment | replay_identity: {:activity, "other"}}, [2, 1], [5]},
          {%{@segment | start: -0.0}, [2, 1], [5]},
          {@segment, [2, 1], [5.0]},
          {@segment, [2, 1.0], [5]}
        ] do
      assert run.(known, s, steps, edges) === run.(%{}, s, steps, edges)
    end
  end
end
