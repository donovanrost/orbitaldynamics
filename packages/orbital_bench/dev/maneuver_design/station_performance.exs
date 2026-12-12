# From orbital_maneuver_design: MIX_ENV=test mix run ../orbital_bench/dev/maneuver_design/station_performance.exs msis 365 4
alias Orbital.Astro.Propagators.Numerical
alias Orbital.ManeuverDesign.{Goal, StationCases, StationKeeping}
[kind, days, degree] = System.argv()

backend =
  if path = System.get_env("MSIS_NIF") do
    :ok = Orbital.Astro.Environment.NRLMSISE00.Native.load(path)
    :native
  else
    :elixir
  end

days = String.to_integer(days)

{b, s, p} =
  StationCases.build(kind, days, 35, degree: String.to_integer(degree), backend: backend)

if kind == "fleet" do
  for workers <- [1, 4] do
    {us, results} =
      :timer.tc(fn ->
        Task.async_stream(
          1..8,
          fn i ->
            sc = %{b.scenario.spacecraft | area_m2: 0.18 + 0.005 * i}

            {:ok, r} =
              StationKeeping.run(%{b | scenario: %{b.scenario | spacecraft: sc}}, s, "bol", p)

            r.plan["total_delta_v_km_s"]
          end,
          max_concurrency: workers,
          timeout: :infinity
        )
        |> Enum.to_list()
      end)

    IO.inspect({workers, us, results})
  end
else
  for method <- [:value_gradient, :value] do
    {us, _} =
      :timer.tc(fn ->
        for _ <- 1..50000, do: apply(Goal, method, [b.scenario.initial_state, :a, b.mu])
      end)

    IO.inspect({method, us / 50000})
  end

  for _ <- 1..3 do
    {wall, {:ok, r}} = :timer.tc(fn -> StationKeeping.run(b, s, "bol", p) end)

    {bare, status} =
      :timer.tc(fn ->
        Numerical.propagate_at(b.scenario, b.forces, b.integrator, [b.scenario.duration_s])
      end)

    IO.inspect(
      {wall, bare, elem(status, 0), length(r.plan["cycles"]), r.plan["termination"], r.metrics}
    )
  end
end
