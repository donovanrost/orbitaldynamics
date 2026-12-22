defmodule AdaptivePropagationBenchmark do
  @moduledoc false
  alias Orbital.Astro.Propagators.{J2, Numerical}
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Numerical.{DOP853, RK4, Gravity, Packed, DenseEphemeris}
  alias Orbital.Foundation.Vector3

  def run(s) do
    s = circular(s)
    day = %{s | duration_s: 86400.0, output_step_s: 86400.0}

    for {label, forces} <- [
          {"two_body", [{Gravity, []}]},
          {"j2", [{Gravity, [degree: 2]}]},
          {"drag", [{Gravity, [degree: 2]}, {AtmosphericDrag, []}]}
        ] do
      ref =
        if label == "two_body",
          do: closed(day),
          else: last(day, forces, {DOP853, settings(1.0e-12)})

      options = for h <- [60, 30, 15, 10, 5, 3, 2], do: {RK4, [max_step_s: h]}
      adaptive = for tol <- [1.0e-3, 1.0e-5, 1.0e-7, 1.0e-9, 1.0e-11], do: {DOP853, settings(tol)}

      doubling =
        for tol <- [1.0e-4, 1.0e-6, 1.0e-8, 1.0e-10],
            do:
              {RK4,
               [
                 integration: :adaptive_step,
                 max_step_s: 300,
                 adaptive_position_tolerance_km: tol,
                 adaptive_velocity_tolerance_km_s: tol / 1000
               ]}

      for {method, opts} = integrator <- options ++ adaptive ++ doubling do
        {us, tr} = median(fn -> propagate(day, forces, integrator) end)
        stats = tr.assumptions.controller.stats

        calls =
          case {method, opts[:integration]} do
            {DOP853, _} -> stats.stage_rhs + stats.initial_rhs + stats.dense_rhs
            {RK4, :adaptive_step} -> 12 * (stats.accepted_step_count + stats.rejected_step_count)
            _ -> 4 * ceil(day.duration_s / opts[:max_step_s])
          end

        if method == DOP853,
          do: IO.inspect({:accepted, label, opts[:abs_position_km], stats.accepted})

        error = distance(List.last(tr.states).position_km, ref) * 1000
        IO.inspect({:work_precision, label, method, opts, us, calls, error}, charlists: :as_lists)
      end
    end

    forces = [{Gravity, [degree: 2]}]

    for dt <- [1, 10, 60], method <- [RK4, DOP853] do
      {us, tr} = median(fn -> propagate(%{s | output_step_s: dt}, forces, {method, []}) end)
      IO.inspect({:cadence, method, dt, us, tr.assumptions.controller.stats})
    end

    fleet(s, forces)
    long_arcs(s)
    {us, tr} = median(fn -> propagate(day, forces, {DOP853, [retain_steps: 100_000]}) end)
    ephem = tr.assumptions.dense_ephemeris
    size = :erts_debug.flat_size(ephem) * :erlang.system_info(:wordsize)
    IO.inspect({:retained_day, us, tuple_size(ephem.segments), size})
    p = s.initial_state

    {dense, _} =
      median(fn ->
        Enum.each(1..10000, fn i ->
          DenseEphemeris.at(ephem, Orbital.Foundation.Epoch.to_seconds(p.epoch) + i / 1000)
        end)
      end)

    {coast, _} =
      median(fn ->
        Enum.each(1..10000, fn i -> J2.coast(p, s.central_body, i / 1000, 10.0) end)
      end)

    IO.inspect({:probe_us, dense / 10000, coast / 10000})
    rhs = fn _, _, _ -> {0.0, 0.0, 0.0} end
    {:ok, opts} = DOP853.prepare(initial_step_s: 10, max_step_s: 10)

    {elapsed, _} =
      median(fn ->
        Orbital.Astro.Propagators.Numerical.Samples.collect(
          %{day | duration_s: 10000, output_step_s: 10000},
          rhs,
          {DOP853, opts}
        )
      end)

    IO.inspect({:trivial_step_us, elapsed / 1000})
  end

  defp long_arcs(s) do
    a = 7000.0
    mu = s.central_body.mu_km3_s2
    t = 100 * 2 * :math.pi() * :math.sqrt(a ** 3 / mu)

    for e <- [0.0, 0.1, 0.7], opts <- [[], settings(1.0e-10)] do
      p = %{
        s.initial_state
        | position_km: {a * (1 - e), 0.0, 0.0},
          velocity_km_s: {0.0, :math.sqrt(mu / a * (1 + e) / (1 - e)), 0.0}
      }

      scenario = %{s | initial_state: p, duration_s: t, output_step_s: t}
      tr = propagate(scenario, [{Gravity, []}], {DOP853, opts})
      q = List.last(tr.states)

      energy = fn y ->
        Vector3.dot(y.velocity_km_s, y.velocity_km_s) / 2 - mu / Vector3.norm(y.position_km)
      end

      momentum = fn y -> Vector3.norm(Vector3.cross(y.position_km, y.velocity_km_s)) end

      IO.inspect(
        {:kepler_100, e, opts, distance(p.position_km, q.position_km) * 1000,
         energy.(q) - energy.(p), momentum.(q) - momentum.(p)}
      )
    end
  end

  defp fleet(s, forces) do
    n = 1024
    states = List.duplicate(s.initial_state, n)
    desc = Numerical.descriptor(s)
    row = %{scenario: s, forces: forces, integrator: {DOP853, []}}
    work = for i <- 0..(n - 1), do: {i, 0, 0, 61}

    for {key, fun} <- [
          scalar: fn ->
            Enum.map(states, fn p ->
              propagate(%{s | initial_state: p}, forces, row.integrator).states
            end)
          end,
          term: fn ->
            {:ok, result} = Numerical.propagate_many(desc, [row], states, work)
            result
          end,
          packed: fn ->
            {:ok, a, b} = Packed.encode(desc, states, work)
            {:ok, result} = Packed.propagate_many(desc, [row], a, b)
            result
          end
        ] do
      {us, _} = median(fun)
      IO.inspect({:fleet, n, key, us})
    end
  end

  defp circular(s) do
    p = %{
      s.initial_state
      | position_km: {7000.0, 0.0, 0.0},
        velocity_km_s: {0.0, :math.sqrt(s.central_body.mu_km3_s2 / 7000), 0.0}
    }

    %{s | initial_state: p}
  end

  defp closed(s) do
    u = s.duration_s * :math.sqrt(s.central_body.mu_km3_s2 / 7000 ** 3)
    {7000 * :math.cos(u), 7000 * :math.sin(u), 0.0}
  end

  defp settings(tol),
    do: [abs_position_km: tol, abs_velocity_km_s: tol / 1000, rel: tol / 7000, max_step_s: 1800]

  defp propagate(s, f, i) do
    {:ok, tr} = Numerical.propagate(s, f, i)
    tr
  end

  defp last(s, f, i), do: List.last(propagate(s, f, i).states).position_km
  defp distance(a, b), do: Vector3.norm(Vector3.subtract(a, b))

  defp median(f) do
    f.()
    samples = for _ <- 1..3, do: :timer.tc(f)
    Enum.sort_by(samples, &elem(&1, 0)) |> Enum.at(1)
  end
end
