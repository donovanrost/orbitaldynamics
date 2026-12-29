defmodule Orbital.Attitude.SlewTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.{AgilityCases, EnvelopeCases, Motion}
  alias Orbital.Foundation.Quaternion, as: Q

  test "fixed holds use the closed direct boundary and a stricter candidate guard" do
    alias Motion.KeepOut
    alias KeepOut.Arc
    point = Arc.point(Q.new!({1, 0, 0, 0}), 5.0)
    rule = %{id: "normal", axis: {1, 0, 0}, reference: {0, 1, 0}, low: 90, high: 180}

    for r <- [rule, %{rule | low: 0, high: 90}] do
      cones = KeepOut.new!([r]).cones
      assert Arc.check([point], cones) == {:ok, %{"normal" => 0.0}}
      assert :inconclusive = Arc.check([point], cones, true)
    end

    edge = KeepOut.new!([%{rule | low: 90 + 5.0e-11}])
    assert :inconclusive = Arc.check([point], edge.cones)
    blocked = KeepOut.new!([%{rule | low: 90 + 1.0e-6}])
    assert {:blocked, _} = Arc.check([point], blocked.cones)
  end

  test "unresolved endpoints allow later blockers and failed searches to take priority" do
    {p, q, limits} = AgilityCases.scenario(nil, 150)
    [sensor] = limits.keep_out.cones
    edge = %{sensor | id: "edge", low: 0, high: 45 - 5.0e-11}

    brake = %{
      sensor
      | id: "brake",
        reference: Q.rotate(Q.increment({0, 0, -41}), {1, 0, 0}),
        low: 2
    }

    spin = %{p | "angular_velocity_inertial_deg_s" => [0, 0, 4]}
    closer = %{q | "quaternion_wxyz" => Tuple.to_list(Q.increment({0, 0, 40}))}

    for {from, to, rule, reason} <- [
          {p, q, sensor, "search_exhausted"},
          {spin, q, brake, "brake_or_ramp_violates"},
          {spin, closer, sensor, "keep_out_inconclusive"}
        ] do
      set = Motion.KeepOut.new!([edge, rule], inconclusive: :refuse)
      config = limits |> Map.delete(:agility) |> Map.put(:keep_out, set)
      assert {:infeasible, %{"reason" => ^reason}} = Motion.transition(from, to, config)
    end
  end

  test "ordered direct, repair, refusal and provider traces before the native switch" do
    {p, q, limits} = AgilityCases.scenario(nil, 150)
    base = Map.delete(limits, :agility)
    spin = Map.put(p, "angular_velocity_inertial_deg_s", [0.1, -0.15, 0.2])
    ramp = Map.put(q, "angular_velocity_inertial_deg_s", [0.3, 0, -0.2])

    plans =
      for dest <- [q, ramp],
          layout <- [:before_slew, :terminal],
          dest == q or layout == :before_slew,
          config <- [base, Map.delete(base, :keep_out)] do
        Motion.transition(spin, dest, config, layout)
      end

    wheels =
      for law <- [:triad, :pinv, :minimax],
          model <- [AgilityCases.model(law), EnvelopeCases.model(law, {0, 0, 1.0e-5})],
          gap <- [30, 150],
          do: AgilityCases.plan(model, gap)

    # First six static caps from the independent detour experiment.
    :rand.seed(:exsss, {813, 471, 52})
    [cone] = base.keep_out.cones

    corpus =
      for i <- 1..6 do
        radius = Enum.at([5, 30, 66], rem(i, 3))
        angle = radius + 1 + :rand.uniform() * (87 - radius)

        pose = fn a, t ->
          %{p | "quaternion_wxyz" => Tuple.to_list(Q.increment({0, 0, a})), "epoch_s" => t}
        end

        Motion.transition(pose.(-angle, 0), pose.(angle, 120), %{
          max_rate_deg_s: 5,
          max_accel_deg_s2: 2,
          settling_s: 0,
          keep_out: Motion.KeepOut.new!([%{cone | low: radius}])
        })
      end

    record = fn event -> Process.put(:trace, [event | Process.get(:trace, [])]) end

    moving = %{
      cone
      | id: "moving",
        reference: fn interval ->
          record.(interval)
          {:ok, {0, 0, 1}, 0, 0, 0}
        end
    }

    set =
      Motion.KeepOut.new!([cone, moving],
        instrument: fn stage, run ->
          record.(stage)
          run.()
        end
      )

    mixed = Motion.transition(p, q, %{base | keep_out: set})
    terms = [plans, wheels, corpus, {mixed, Process.get(:trace)}]
    assert {:ok, _} = mixed
    assert :search in Process.get(:trace)

    if :os.type() == {:unix, :darwin} and
         String.starts_with?(to_string(:erlang.system_info(:system_architecture)), "aarch64") do
      assert Enum.map(terms, fn rows ->
               Base.encode16(
                 :crypto.hash(:sha256, :erlang.term_to_binary(rows, [:deterministic]))
               )
             end) == [
               "5118A74BCAF656144506B797D0312AD150DF6428BD0C14A83D3EC6432C072DDA",
               "B8304511DD6D6A670D0544D5A085BA86101EEA344095CD9C714A7EC92DE94CE0",
               "0ECF9972AB9042CCCD1859DC3CF74108449E2B1ACF8B7EE85240BAD20211EBF7",
               "F525E9100C723A7C57F88D6F13FFFBB698B43F551503AE11FD9000B5A0F9C9C5"
             ]
    end
  end
end
