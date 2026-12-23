Code.require_file("../test/support/cases.ex", __DIR__)

defmodule DeploymentBench do
  alias Orbital.Deployment.{Input, Drift, Windows, Weather, Replay}
  alias Orbital.Astro.Environment.NRLMSISE00.Native

  def run do
    if File.exists?("../orbital_astro/native/msis/target/release/liborbital_msis.so") do
      :ok = Native.load("../orbital_astro/native/msis/target/release/liborbital_msis")
    end

    for mode <- ["drag", "propulsive"], n <- [12, 48, 200] do
      phases = for k <- 0..(n - 1), do: 1 + 6 * k / (n - 1)
      input = DeploymentCases.input(mode, phases)

      craft =
        for {v, i} <- Enum.with_index(input["craft"]),
            do: Map.put(v, "phase_offset_deg", 0.001 * i)

      c = Input.prepare(Map.put(input, "craft", craft), [])
      plan(c)
      timings = for _ <- 1..5, do: plan(c)
      IO.inspect({mode, n, c.backend, Enum.zip_with(timings, &median/1)}, charlists: :as_lists)
    end

    for backend <- [:elixir, :native], backend == :elixir or Native.available?() do
      c = Input.prepare(DeploymentCases.input("propulsive", [0]), backend: backend)

      replay = fn ->
        %{status: "complete"} = Replay.run(c, [%{burns: [], t: 86400.0}], c.forecast, [])
      end

      replay.()
      IO.inspect({backend, median(for _ <- 1..5, do: elem(:timer.tc(replay), 0))})
    end

    {us, r} = :timer.tc(fn -> Orbital.Deployment.study!(DeploymentCases.sensitivity()) end)
    IO.inspect({:sensitivity, us})

    for row <- r["replays"],
        do:
          IO.inspect(
            {row["actual"]["band"], row["variant"], row["status"], row["max_phase_error_deg"],
             row["mean_altitude_loss_km"]}
          )
  end

  defp median(xs), do: Enum.at(Enum.sort(xs), div(length(xs), 2))

  defp plan(c) do
    t = List.last(c.times)
    {density, table} = :timer.tc(fn -> Weather.table(c) end)
    c = Map.put(c, :table, table)

    {generation, matrix} =
      :timer.tc(fn ->
        if c.mode == "drag",
          do: Windows.prepare(c, 0.0, t, 1.0),
          else: Drift.matrix(c, Drift.prepare(c), t)
      end)

    {matching, plans} =
      :timer.tc(fn ->
        if c.mode == "drag", do: Windows.solve(matrix, c, false), else: Drift.solve(matrix, c)
      end)

    true = is_list(plans)
    [density, generation, matching, density + generation + matching]
  end
end

DeploymentBench.run()
