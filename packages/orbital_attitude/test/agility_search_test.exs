defmodule Orbital.Attitude.AgilitySearchTest do
  # Call counts cover all processes during the trace session.
  use ExUnit.Case, async: false
  alias Orbital.Attitude.{AgilityCases, Motion, Native}
  alias Motion.KeepOut.{Arc, Search}
  alias Orbital.Foundation.Quaternion, as: Q

  test "one directional batch per search, with scalar evidence for every winning leg" do
    Code.ensure_loaded!(Native)
    mfa = {Native, :agility_limits, 5}
    session = :trace.session_create(:agility_batch, self(), [])
    on_exit(fn -> :trace.session_destroy(session) end)

    for law <- [:triad, :pinv, :minimax], front <- [true, false] do
      model = AgilityCases.model(law)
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
end
