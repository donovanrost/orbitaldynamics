# Benchmark of `OrbitalDynamics.Schema.validate_artifact/1` on the checked-in campaign artifacts.
#
#   cd packages/orbital_dynamics && mix run ../../refactor/scripts/BF4/validate_bench.exs
#   PROFILE=1 mix run ../../refactor/scripts/BF4/validate_bench.exs   # adds a :tprof call-time profile
#
# Wall time is noisy on a shared machine, so each call also reports the reductions it executed
# (deterministic work metric, in millions).
#
# Prints the cold (first) call and the median/min of the following warm calls per artifact.
alias OrbitalDynamics.Schema

files = ~w(
  study_results/leo_constellation_campaign.json
  study_results/leo_constellation_campaign_repair_v2.json
  study_results/leo_constellation_campaign_strategy_v3.json
)

warm_runs = String.to_integer(System.get_env("RUNS", "3"))

time = fn fun ->
  {:reductions, before} = Process.info(self(), :reductions)
  {micro, result} = :timer.tc(fun)
  {:reductions, after_} = Process.info(self(), :reductions)
  Process.put(:last_reductions, (after_ - before) / 1_000_000)
  {micro / 1_000_000, result}
end

for file <- files do
  {load_s, artifact} = time.(fn -> file |> File.read!() |> :json.decode() end)
  contract = artifact["schema_contract"]
  {cold, result} = time.(fn -> Schema.validate_artifact(artifact) end)
  status = elem(result, 0)
  warm = for _ <- 1..warm_runs, do: elem(time.(fn -> Schema.validate_artifact(artifact) end), 0)
  warm_mreds = Process.get(:last_reductions)
  sorted = Enum.sort(warm)
  median = Enum.at(sorted, div(length(sorted), 2))

  IO.puts(
    "#{Path.basename(file)} (#{contract}, #{status}): load #{Float.round(load_s, 2)}s, " <>
      "cold #{Float.round(cold, 2)}s, warm median #{Float.round(median, 2)}s, " <>
      "min #{Float.round(hd(sorted), 2)}s, warm #{Float.round(warm_mreds, 1)}M reductions"
  )

  if System.get_env("PROFILE") == "1" and String.contains?(file, "strategy") do
    :tprof.profile(fn -> Schema.validate_artifact(artifact) end, %{type: :call_time, set_on_spawn: true})
    |> then(fn {_, [{_, res}]} -> res end)
    |> then(&:tprof.format(:tprof.inspect(&1, :measurement, :time), %{}))
    |> IO.puts()
  end
end
