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
