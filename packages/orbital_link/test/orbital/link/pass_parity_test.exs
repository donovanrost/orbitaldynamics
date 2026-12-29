defmodule Orbital.Link.PassParityTest do
  use ExUnit.Case, async: true
  alias Orbital.Link.{Antenna, FrozenPassSolver, PassCapacity, PassExample, Transmission}
  import PassExample

  defp recorded(fun) do
    Process.put(:times, [])

    result =
      try do
        fun.(fn t -> Process.put(:times, [t | Process.get(:times)]) end)
      rescue
        e -> {e.__struct__, Exception.message(e)}
      end

    {result, Enum.reverse(Process.delete(:times))}
  end

  defp compare(g, d \\ declaration(), k \\ controls()) do
    p = PassCapacity.prepare(d, policy())

    {expected, times} =
      recorded(fn record ->
        sample = fn t ->
          record.(t)
          x = g.(t)

          cn0 =
            case PassCapacity.sample(p, x) do
              {:ok, v} -> v
              _ -> nil
            end

          {x.elevation_deg, cn0}
        end

        FrozenPassSolver.integrate(sample, p.frontier, contact(), p.policy, k)
      end)

    {actual, calls} =
      recorded(fn record ->
        PassCapacity.build(
          contact(),
          p,
          fn t ->
            record.(t)
            g.(t)
          end,
          source(),
          k
        )
      end)

    assert calls === times

    if is_map(expected) do
      assert Map.take(actual, Map.keys(expected)) === expected
      core = actual |> Map.delete("id") |> Map.merge(expected)

      assert actual["id"] ==
               "downlink_pass_capacity:" <> Orbital.Artifact.Encoding.content_digest(core)

      assert :ok == PassCapacity.replay(actual, p, g)
    else
      assert actual === expected
    end

    actual
  end

  test "constant integral, equal margins, mask boundary and interrupted service" do
    pass = compare(fn _ -> geometry(100, 5) end)
    assert pass["supported_bits"] == 598 * 4.0e6
    assert pass["evaluation_count"] == 61
    assert %{"minimum_at_s" => +0.0, "maximum_at_s" => 600.0} = pass["observed_margin_db"]
    assert Enum.at(pass["elevation_dwell_s"], 1) == 600.0
    assert compare(fn t -> geometry(100, t / 20) end)["evaluation_count"] == 75
    a = compare(fn t -> geometry(100, if(t < 81 or t >= 99, do: 30, else: 0)) end)
    assert a["evaluation_count"] == 89
    assert a["supported_bits"] == 2_311_998_046.875
    assert [_, _] = a["segments"]
  end

  test "callback order, cache and first failure survive all refinement phases" do
    for fail_at <- [nil, 20.0, 85.0, 215.0] do
      a =
        compare(fn t ->
          if t == fail_at, do: raise(ArgumentError, "probe #{t}")
          geometry(if(t < 213 or t > 391, do: 1.0e7, else: 100), if(t < 81, do: 0, else: 40))
        end)

      if fail_at, do: assert(a == {ArgumentError, "probe #{fail_at}"})
    end
  end

  test "coarse sampling misses an interior outage, even with tight tolerance" do
    g = fn t -> geometry(100, if(t > 41 and t < 49, do: 0, else: 30)) end
    assert [_] = compare(g)["segments"]
    assert [_, _] = compare(g, declaration(), %{controls() | "max_step_s" => 1})["segments"]
  end

  test "directional patterns include matched ground table interpolation" do
    {:ok, table} =
      Antenna.Table.from_csv("theta_deg,gain_dbi\n0,5\n45,5\n90,-100\n135,5\n180,5\n")

    for pattern <- [table, Antenna.cosine(6, 3, -25), Antenna.gaussian(6, 80, -25)] do
      compare(
        fn t ->
          theta = t * :math.pi() / 600
          %{geometry(500, 35) | los: {:math.sin(theta), 0, :math.cos(theta)}}
        end,
        put_in(declaration().spacecraft.pattern, pattern)
      )
    end
  end

  test "equal positive volumes favor the slower eligible clock" do
    mode = Map.put(declaration().mode, "symbol_rates_sps", [2, 1])
    {:ok, f} = Transmission.prepare(mode, 5, 1)
    sample = fn t -> {5, Transmission.row(f, if(t <= 2, do: 1, else: 0)).closure_c_n0_db_hz} end

    for solver <- [FrozenPassSolver, PassCapacity.Solver] do
      {a, times} =
        recorded(fn record ->
          solver.integrate(
            fn t ->
              record.(t)
              sample.(t)
            end,
            f,
            %{"starts_at_s" => 0.0, "ends_at_s" => 4.0},
            %{policy() | "acquisition_s" => 0},
            %{"max_step_s" => 1, "time_tolerance_s" => 0.125}
          )
        end)

      assert times === [0.0, 1.0, 2.0, 3.0, 4.0, 2.5, 2.25, 2.125]
      assert a["supported_bits"] == 4
      assert a["symbol_rate_sps"] == 1
    end
  end
end
