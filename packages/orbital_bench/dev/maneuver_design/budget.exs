# From orbital_maneuver_design, run MIX_ENV=test mix run ../orbital_bench/dev/maneuver_design/budget.exs
alias Orbital.Components.Catalog
alias Orbital.ManeuverDesign.Budget
alias Orbital.Propulsion

design = Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_design.json")
         |> File.read!() |> JSON.decode!()
catalog = Catalog.load!()
compile = fn -> Propulsion.compile(design, catalog) end
conditions = Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_conditions.json") |> File.read!() |> JSON.decode!()
{:ok, compiled} = compile.()
{:ok, %{system: system}} = Propulsion.instantiate(compiled, conditions)
entry = %{"mode" => "bol", "category" => "drag", "phase" => "OP", "delta_v_m_s" => 0.01, "source" => "Timing case"}

measure = fn label, iterations, f ->
  f.()
  times = for _ <- 1..9 do
    {us, :ok} = :timer.tc(fn -> Enum.each(1..iterations, fn _ -> {:ok, _} = f.() end) end)
    us / iterations
  end
  IO.puts("#{label} warm median #{Enum.at(Enum.sort(times), 4)} µs")
end

measure.("compile", 50, compile)
measure.("operating point lookup", 100_000, fn -> Propulsion.operating_point(system, "bol") end)
for {count, iterations} <- [{20, 40}, {1000, 2}] do
  entries = List.duplicate(entry, count)
  {:ok, %{"status" => "pass", "rows" => rows}} = Budget.evaluate(system, entries)
  ^count = length(rows)
  measure.("validated budget, #{count} rows", iterations, fn -> Budget.evaluate(system, entries) end)
end
