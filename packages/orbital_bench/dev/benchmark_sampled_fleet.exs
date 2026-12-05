# MIX_ENV=test mix run dev/benchmark_sampled_fleet.exs [spacecraft] [requests] [workers] [--distinct-sites] [--screen-pairs]
alias OrbitalDynamics.MissionAnalysis.ReferenceMission

{opts, args} =
  OptionParser.parse!(System.argv(), strict: [distinct_sites: :boolean, screen_pairs: :boolean])

{count, demand, workers} =
  case args do
    [] -> {6000, 1, 1}
    [n, r] -> {String.to_integer(n), String.to_integer(r), 1}
    [n, r, w] -> {String.to_integer(n), String.to_integer(r), String.to_integer(w)}
    _ -> raise ArgumentError, "expected spacecraft count and request count and optional workers"
  end

max_requests = if opts[:distinct_sites], do: 100, else: 9

unless count in 1..6000 and demand in 1..max_requests,
  do:
    raise(ArgumentError, "benchmark supports 1..6000 spacecraft and 1..#{max_requests} requests")

base = ReferenceMission.load!(Application.app_dir(:orbital_mission_reference, "priv/studies/small_constellation.json"))
prototype = hd(base["assets"])

assets =
  for i <- 0..(count - 1) do
    %{
      prototype
      | "id" => "fleet-#{i}",
        "initial_argument_of_latitude_deg" => rem(i * 137, 360),
        "local_time_ascending_node_h" => rem(div(i, 360) + 18, 24)
    }
  end

requests =
  if opts[:distinct_sites] do
    template = hd(base["requests"])

    for i <- 0..(demand - 1) do
      target = %{
        template["target"]
        | "id" => "site-#{i}",
          "latitude_deg" => rem(i * 37, 141) - 70,
          "longitude_deg" => rem(i * 137, 360) - 180
      }

      %{template | "id" => "service-#{i}", "target" => target}
    end
  else
    Enum.take(base["requests"], demand)
  end

mission = %{base | "assets" => assets, "requests" => requests}

{micros, report} =
  :timer.tc(fn ->
    ReferenceMission.run!(mission,
      include_samples: false,
      discovery_workers: workers,
      screen_pairs: Keyword.get(opts, :screen_pairs, false)
    )
  end)

unless length(report["analyses"]) == count * demand, do: raise("missing pair analyses")

IO.puts(
  :json.encode(%{
    screened_pairs: Enum.count(report["analyses"], &Map.has_key?(&1, "sampled_pair_screen")),
    sampled_model_evaluations:
      Enum.sum(Enum.map(report["analyses"], & &1["evaluated_sample_count"])),
    schedule_sha256:
      :crypto.hash(
        :sha256,
        :erlang.term_to_binary(
          Map.take(
            report,
            ~w(requests opportunities activities selection_decisions remaining_resource_budgets)
          ),
          [:deterministic]
        )
      )
      |> Base.encode16(case: :lower),
    spacecraft: count,
    requests: demand,
    sites: length(Enum.uniq_by(requests, & &1["target"])),
    discovery_workers: workers,
    horizon_s: mission["duration_s"],
    output_step_s: mission["sample_step_s"],
    planning_including_propagation_s: micros / 1_000_000,
    pair_statuses: Enum.frequencies_by(report["analyses"], & &1["status"]),
    opportunities: length(report["opportunities"]),
    scheduled: length(report["activities"])
  })
)
