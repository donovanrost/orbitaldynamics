# Run from orbital_astro with ERL_FLAGS="+S 1:1" mix run <script>.
# Each line is workload, repetitions, elapsed microseconds, GC-reclaimed words.
alias Orbital.Foundation.{CentralBody, Frame, Epoch, StateVector, Spacecraft}
alias Orbital.Astro.{Scenario, ForceModels.AtmosphericDrag}
alias Orbital.Astro.Propagators.{TwoBody, TwoBodyDrag, J2, J2Drag, Numerical}

defmodule PropagationTiming do
  def measure(name, n, fun) do
    fun.()
    :erlang.garbage_collect()
    {_, before_words, _} = :erlang.statistics(:garbage_collection)
    {us, :ok} = :timer.tc(fn -> Enum.each(1..n, fn _ -> fun.() end) end)
    :erlang.garbage_collect()
    {_, after_words, _} = :erlang.statistics(:garbage_collection)
    IO.puts(Enum.join([name, n, us, after_words - before_words], ","))
  end
end

b = CentralBody.earth()

s =
  StateVector.new!(
    {6778.137, 100.0, 51.0},
    {-0.3, 7.6, 0.81},
    Epoch.new!(12345.125, :tdb),
    Frame.earth_inertial_j2000()
  )

sc = Spacecraft.new!(:sat, 100.0, area_m2: 4.0, drag_coefficient: 2.2)
hour = Scenario.new!(:orbit, sc, s, duration_s: 3600.0, output_step_s: 60.0, central_body: b)
day = %{hour | duration_s: 86400.0, output_step_s: 30.0}
step = %{hour | duration_s: 10.0, output_step_s: 10.0}
measure = &PropagationTiming.measure/3

for {preset, n} <- [{TwoBody, 25}, {J2, 25}, {TwoBodyDrag, 1}, {J2Drag, 5}] do
  measure.(preset.id() <> "_step", n * 200, fn ->
    {:ok, _} = preset.propagate(step, max_step_s: 10.0)
  end)

  measure.(preset.id() <> "_hour", n, fn ->
    {:ok, _} = preset.propagate(hour, max_step_s: 10.0)
  end)
end

for h <- [1, 10, 30],
    do: measure.("coast_#{h}", 10000, fn -> {:ok, _} = J2.coast(s, b, h, 10.0) end)

measure.("j2_stream_day", 4, fn ->
  {:ok, _, _} = J2.propagate_into(day, [max_step_s: 10.0], &Enum.count/1)
end)

measure.("j2_components", 100_000, fn ->
  J2.acceleration_components(s.position_km, b.mu_km3_s2, b.equatorial_radius_km, b.j2)
end)

measure.("drag_evidence", 2000, fn -> {:ok, _} = AtmosphericDrag.evaluate(s, sc, b) end)
measure.("j2_drag_evidence", 2000, fn -> {:ok, _} = J2Drag.acceleration_components(s, sc, b) end)

if Code.ensure_loaded?(Numerical) do
  specs = [{Numerical.Gravity, [degree: 2]}]

  for {label, forces} <- [
        {"gravity", specs},
        {"drag", [{AtmosphericDrag, []}]},
        {"combined", specs ++ [{AtmosphericDrag, []}]}
      ] do
    {:ok, prepared} = Orbital.Astro.ForceModels.Force.prepare_all(forces, hour)
    rhs = Orbital.Astro.ForceModels.Force.compile(prepared)

    measure.(label <> "_rhs", 10000, fn ->
      {_, _, _} = rhs.(s.epoch.seconds_since_j2000, s.position_km, s.velocity_km_s)
    end)
  end
end

if "--fleet" in System.argv() do
  for count <- [1, 64, 1024] do
    fleet =
      for index <- 0..(count - 1) do
        angle = 2.0 * :math.pi() * index / count

        rotate = fn {x, y, z} ->
          {x * :math.cos(angle) - y * :math.sin(angle),
           x * :math.sin(angle) + y * :math.cos(angle), z}
        end

        %{s | position_km: rotate.(s.position_km), velocity_km_s: rotate.(s.velocity_km_s)}
      end

    measure.("scalar_fleet_#{count}", 1, fn ->
      Enum.each(fleet, fn state ->
        {:ok, _} = J2.propagate(%{hour | initial_state: state}, max_step_s: 10.0)
      end)
    end)

    measure.("retained_fleet_#{count}", 1, fn ->
      Enum.map(fleet, fn state ->
        {:ok, trajectory} = J2.propagate(%{hour | initial_state: state}, max_step_s: 10.0)
        trajectory.states
      end)
    end)

    if Code.ensure_loaded?(Numerical) do
      desc = apply(Numerical, :descriptor, [hour])

      row = %{
        scenario: hour,
        forces: [{Numerical.Gravity, [degree: 2]}],
        integrator: {Numerical.RK4, [max_step_s: 10.0]}
      }

      work = Enum.map(0..(count - 1), fn i -> {i, 0, 0, 61} end)

      measure.("term_fleet_#{count}", 1, fn ->
        {:ok, _} = apply(Numerical, :propagate_many, [desc, [row], fleet, work])
      end)

      measure.("encode_fleet_#{count}", 10, fn ->
        {:ok, _, _} = apply(Numerical.Packed, :encode, [desc, fleet, work])
      end)

      {:ok, state_bytes, work_bytes} = apply(Numerical.Packed, :encode, [desc, fleet, work])

      measure.("decode_fleet_#{count}", 10, fn ->
        {:ok, _, _} = apply(Numerical.Packed, :decode, [desc, state_bytes, work_bytes])
      end)

      if count == 64 do
        drag = %{row | forces: row.forces ++ [{AtmosphericDrag, []}]}
        mixed = Enum.map(work, fn {i, _, first, n} -> {i, rem(i, 2), first, n} end)

        measure.("mixed_fleet_64", 1, fn ->
          {:ok, _} = apply(Numerical, :propagate_many, [desc, [row, drag], fleet, mixed])
        end)
      end

      measure.("packed_fleet_#{count}", 1, fn ->
        {:ok, states, jobs} = apply(Numerical.Packed, :encode, [desc, fleet, work])
        {:ok, _} = apply(Numerical.Packed, :propagate_many, [desc, [row], states, jobs])
      end)
    end
  end
end

# The original derivative and step functions are private. Expose just these
# functions in the disposable benchmark VM after all public-path timings.
# Recompile the checkout's own source without changing its arithmetic.
if "--kernels" in System.argv() do
  expose = fn module, names ->
    source = to_string(module.module_info(:compile)[:source])

    code =
      Enum.reduce(names, File.read!(source), fn name, text ->
        String.replace(text, "  defp #{name}(", "  def #{name}(")
      end)

    Code.compile_string(code, source)
  end

  Code.compiler_options(ignore_module_conflict: true)
  t = s.epoch.seconds_since_j2000
  r = s.position_km
  v = s.velocity_km_s
  prepared? = Code.ensure_loaded?(Numerical)

  if prepared? do
    expose.(Numerical.RK4, [:step])
    expose.(J2Drag, [:capture_environment_policy, :dynamics])
  else
    for preset <- [TwoBody, J2, TwoBodyDrag], do: expose.(preset, [:derivative, :rk4_step])
    expose.(J2Drag, [:capture_environment_policy, :derivative, :rk4_step])
  end

  {:ok, policy} = apply(J2Drag, :capture_environment_policy, [hour, []])

  for preset <- [TwoBody, J2, TwoBodyDrag, J2Drag] do
    {stage, step} =
      if prepared? do
        forces =
          case preset do
            TwoBody -> [{Numerical.Gravity, []}]
            J2 -> [{Numerical.Gravity, [degree: 2]}]
            TwoBodyDrag -> [{Numerical.Gravity, []}, {AtmosphericDrag, []}]
            J2Drag -> []
          end

        rhs =
          if preset == J2Drag do
            apply(J2Drag, :dynamics, [hour, policy])
          else
            {:ok, prepared} = Orbital.Astro.ForceModels.Force.prepare_all(forces, hour)
            Orbital.Astro.ForceModels.Force.compile(prepared)
          end

        {fn -> {v, rhs.(t, r, v)} end,
         fn -> apply(Numerical.RK4, :step, [rhs, {t, r, v}, 10.0]) end}
      else
        {state, params} =
          case preset do
            TwoBody -> {{r, v}, [b.mu_km3_s2]}
            J2 -> {{r, v}, [b.mu_km3_s2, b.equatorial_radius_km, b.j2]}
            TwoBodyDrag -> {s, [hour, []]}
            J2Drag -> {s, [hour, policy]}
          end

        {fn -> apply(preset, :derivative, [state | params]) end,
         fn -> apply(preset, :rk4_step, [s, 10.0 | params]) end}
      end

    measure.(preset.id() <> "_derivative", 10000, stage)
    measure.(preset.id() <> "_rk4", 2500, step)
  end
end

if "--adaptive" in System.argv() do
  Code.require_file("adaptive_propagation.exs", __DIR__)
  AdaptivePropagationBenchmark.run(hour)
end

if "--variational" in System.argv() do
  alias Numerical.{DOP853, Gravity, Packed, RK4}

  median = fn fun ->
    fun.()

    samples =
      for _ <- 1..7 do
        :erlang.garbage_collect()
        {_, words, _} = :erlang.statistics(:garbage_collection)
        {:reductions, r} = Process.info(self(), :reductions)
        {us, value} = :timer.tc(fun)
        {:reductions, stop} = Process.info(self(), :reductions)
        :erlang.garbage_collect()
        {_, after_words, _} = :erlang.statistics(:garbage_collection)
        {us, stop - r, after_words - words, :erlang.external_size(value)}
      end

    for i <- 0..3, do: samples |> Enum.map(&elem(&1, i)) |> Enum.sort() |> Enum.at(3)
  end

  for {model, forces} <- [
        {"central", [{Gravity, []}]},
        {"J2", [{Gravity, [degree: 2]}]},
        {"drag", [{Gravity, [degree: 2]}, {AtmosphericDrag, []}]}
      ],
      {module, settings} = integrator <- [{RK4, [max_step_s: 10.0]}, {DOP853, []}],
      mode <- if(model == "drag", do: [:off, :stm, :cd], else: [:off, :stm]) do
    run = fn ->
      case mode do
        :off ->
          Numerical.propagate(hour, forces, integrator)

        :stm ->
          Numerical.propagate_variational(hour, forces, integrator, [])

        :cd ->
          Numerical.propagate_variational(hour, forces, integrator,
            parameters: [{:force, 1, :drag_coefficient}]
          )
      end
    end

    {:ok, result} = run.()
    ctrl = Map.get(result, :trajectory, result).assumptions.controller

    calls =
      if module == RK4,
        do: 4 * round(hour.duration_s / settings[:max_step_s]),
        else: ctrl.stats.initial_rhs + ctrl.stats.stage_rhs + ctrl.stats.dense_rhs

    IO.inspect({:scalar, model, module, mode, calls, median.(run)})
  end

  for n <- [1, 64, 1024] do
    short = %{hour | duration_s: 600.0, output_step_s: 600.0}
    desc = Numerical.descriptor(short)

    states =
      for i <- 1..n,
          do: %{s | position_km: put_elem(s.position_km, 2, elem(s.position_km, 2) + 0.01 * i)}

    row = %{scenario: short, forces: [{Gravity, [degree: 2]}], integrator: {DOP853, []}}
    jobs = for i <- 0..(n - 1), do: {i, 0, 0, 2}
    {:ok, st, work} = Packed.encode(desc, states, jobs)

    for {label, run} <- [
          {:scalar,
           fn ->
             Enum.map(states, fn state ->
               Numerical.propagate_variational(
                 %{short | initial_state: state},
                 row.forces,
                 row.integrator,
                 []
               )
             end)
           end},
          {:term,
           fn -> Numerical.propagate_many(desc, [row], states, jobs, outputs: [:state, :stm]) end},
          {:packed,
           fn -> Packed.propagate_many(desc, [row], st, work, outputs: [:state, :stm]) end},
          {:encode, fn -> Packed.encode(desc, states, jobs) end},
          {:decode, fn -> Packed.decode(desc, st, work) end}
        ] do
      IO.inspect({:fleet, n, label, median.(run)})
    end
  end
end
