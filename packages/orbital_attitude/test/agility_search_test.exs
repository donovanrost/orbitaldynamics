defmodule Orbital.Attitude.AgilitySearchTest do
  # Call counts cover all processes during the trace session.
  use ExUnit.Case, async: false
  alias Orbital.Attitude.{AgilityCases, EnvelopeCases, Motion, Native}
  alias Motion.KeepOut.{Arc, Search}
  alias Orbital.Foundation.Quaternion, as: Q

  test "one wheel batch per search, with scalar evidence for every winning leg" do
    Code.ensure_loaded!(Native)
    session = :trace.session_create(:agility_batch, self(), [])
    on_exit(fn -> :trace.session_destroy(session) end)

    for law <- [:triad, :pinv, :minimax], front <- [true, false], stored <- [true, false] do
      {mfa, model} =
        if stored do
          {{Native, :envelope_limits, 4}, EnvelopeCases.model(law, {0, 0, 1.0e-5})}
        else
          {{Native, :agility_limits, 5}, AgilityCases.model(law)}
        end

      {p, q, limits} = AgilityCases.scenario(model, 150)
      limits = %{limits | agility: Motion.Envelope.bind(model, p, q)}
      from = Q.new!(p["quaternion_wxyz"])
      target = Q.new!(q["quaternion_wxyz"])
      arc = %{Arc.arc(from, Q.delta(from, target), 2.0, 40.0, 4.0) | origin: 100}
      assert {:blocked, obstruction} = Arc.check([arc], limits.keep_out.cones)
      assert 1 = :trace.function(session, mfa, true, [:call_count])
      result = Search.run(arc, obstruction, target, 100, front, limits)
      assert {:call_count, 1} = :trace.info(session, mfa, :call_count)
      :trace.function(session, mfa, false, [:call_count])
      assert result.tried == 40
      legs = result.best.legs
      assert hd(legs).q === from
      path = Enum.map(legs, & &1.q) ++ [target]
      start = if front, do: arc.t, else: arc.stop - result.best.dt

      {expected, _} =
        Enum.map_reduce(Search.legs(path, limits), start, fn leg, t ->
          stop = t + leg.ta + leg.tc + leg.ta
          {%{leg | origin: arc.origin, t: t, stop: stop}, stop}
        end)

      assert :erlang.term_to_binary(legs) == :erlang.term_to_binary(expected)
    end
  end

  test "a refusal skips later overflow, and earlier visits precede a reached overflow" do
    q = Q.new!({1, 0, 0, 0})
    z = Q.increment({0, 0, 90})
    x = Q.multiply(z, Q.increment({10, 0, 0}))
    model = AgilityCases.model(:triad)
    # Force overflow only on the X projection of an otherwise finite model.
    model = put_in(model.hardware.inertia, {{1.0e308, 0, 0}, {0, 3, 0}, {0, 0, 4}})

    limits = %{
      agility: Map.merge(model, %{l: {0.15, 0.15, 0}, radius: 0.0}),
      max_rate_deg_s: 200,
      max_accel_deg_s2: 1
    }

    visit = fn build, index ->
      try do
        build.()
        send(self(), {:visited, index})
      catch
        {:wheel_limit, reason} -> send(self(), {:refused, index, reason})
      end

      index + 1
    end

    assert_raise ArithmeticError, fn ->
      Search.stored_batch([[q, z, x], [q, q], [z, x]], limits, 0, visit)
    end

    assert_received {:refused, 0, "wheel_envelope_exceeded"}
    assert_received {:visited, 1}
    refute_received {:visited, 2}
  end
end
