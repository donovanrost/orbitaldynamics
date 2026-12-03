# Run a single size per VM under /usr/bin/time -l to capture peak process RSS.
alias OrbitalDynamics.MissionAnalysis.{
  ConstellationScaling,
  ConstellationBenchmark,
  ReferenceMission
}

alias OrbitalDynamics.MissionAnalysis.Resource.Runner
[size_arg | flags] = System.argv()
size = String.to_integer(size_arg)

{opts, []} =
  OptionParser.parse!(flags,
    strict: [
      screen: :boolean,
      shared_sun: :boolean,
      profile_path: :boolean,
      limb_intervals: :boolean
    ]
  )

{mission, study} = ConstellationScaling.distinct_inputs!(size)
screen = opts[:limb_intervals] || Keyword.get(opts, :screen, false)
shared_sun = Keyword.get(opts, :shared_sun, false)

study =
  if shared_sun, do: put_in(study, ["path_constraints", "reuse_sun_checks"], true), else: study

controls =
  if screen,
    do: [
      include_samples: false,
      refined_screen: true,
      limb_intervals: opts[:limb_intervals] || false
    ],
    else: [include_samples: false]

# One VM per run. OTP call-time counters avoid copying arguments or report terms.
# Separate the initial J2 integrations and final resource replay. OTP charges
# nested traced callees separately from their caller.
probes = [
  {ReferenceMission, :propagate_reference!, 2},
  {OrbitalDynamics.MissionAnalysis, :analyze_pairs, 10},
  {OrbitalDynamics.MissionAnalysis, :schedule_selected, 9},
  {Runner, :finish, 5}
]

for {m, _, _} = mfa <- probes do
  Code.ensure_loaded!(m)
  :erlang.trace_pattern(mfa, true, [:call_time])
end

# Only trace the fixed fixture's actual callbacks. Arity-only messages keep
# states, sessions and the growing planner cache out of the tracer mailbox.
defmodule RefinedFleetPathProfile do
  alias OrbitalDynamics.MissionAnalysis.{Models.Illumination, Path}
  alias Path.Checks.{Angular, ReflectedBeam}

  def start do
    tracer = spawn_link(fn -> collect("scheduling", %{}) end)

    probes = [
      {{Path.Runner, :begin_horizon, 1}, [{:_, [], [{:message, :horizon}]}]},
      {{Angular, :evaluate, 4},
       [
         {[:_, :_, :_, %{kind: :"$1"}], [], [{:message, :"$1"}]}
       ]},
      {{ReflectedBeam, :evaluate, 4},
       [
         {[:_, :_, %{"parameters" => %{"optical_behavior" => "blocked_by_assumption"}}, :_], [],
          [{:message, "reflected_beam_blocked"}]},
         {[:_, :_, %{"parameters" => %{"optical_behavior" => "reflecting"}}, :_], [],
          [{:message, "reflected_beam_reflecting"}]},
         {:_, [], [{:message, "reflected_beam_other"}]}
       ]},
      {{Illumination, :activity_mode, 2}, [{:_, [], [{:message, "service_mode"}]}]}
    ]

    for {{m, _, _} = mfa, spec} <- probes do
      Code.ensure_loaded!(m)
      1 = :erlang.trace_pattern(mfa, spec, [:local])
    end

    :erlang.trace(self(), true, [:call, :arity, {:tracer, tracer}])
    tracer
  end

  def finish(tracer) do
    ref = :erlang.trace_delivered(self())

    receive do
      {:trace_delivered, _, ^ref} -> :ok
    end

    send(tracer, {:finish, self()})

    receive do
      {:counts, counts} -> counts
    end
  end

  defp collect(phase, counts) do
    receive do
      {:trace, _, :call, _, :horizon} ->
        collect("final_horizon", counts)

      {:trace, _, :call, _, rule} when is_binary(rule) ->
        counts =
          Map.update(counts, phase, %{rule => 1}, fn rows ->
            Map.update(rows, rule, 1, &(&1 + 1))
          end)

        collect(phase, counts)

      {:finish, caller} ->
        send(caller, {:counts, counts})
    end
  end
end

tracer =
  if opts[:profile_path] do
    RefinedFleetPathProfile.start()
  else
    :erlang.trace(self(), true, [:call])
    nil
  end

started = System.monotonic_time(:millisecond)

result =
  try do
    {summary, report} = ConstellationBenchmark.run_case!(mission, study, size, controls)

    decisions =
      Map.take(
        report,
        ~w(requests opportunities activities selection_decisions remaining_resource_budgets)
      )

    %{
      "status" => "completed",
      # Hash one pair at a time to avoid a serialized copy of the entire fleet report.
      "analysis_sha256" =>
        report["analyses"]
        |> Enum.reduce(:crypto.hash_init(:sha256), fn row, digest ->
          :crypto.hash_update(digest, :erlang.term_to_binary(row, [:deterministic]))
        end)
        |> :crypto.hash_final()
        |> Base.encode16(case: :lower),
      "timings" => summary["timings"],
      "planning_status" => summary["planning_status"],
      "path_evaluations" =>
        get_in(report, ["attitude_planning", "path_constraints", "rule_evaluation_count"]),
      "resource_status" => summary["resource_status"],
      "horizon_asset_status_counts" =>
        Enum.frequencies_by(report["attitude_planning"]["horizon_coverage"]["assets"], fn {_, row} ->
          row["status"]
        end),
      "opportunities" => summary["opportunity_count"],
      "scheduled" => summary["scheduled_count"],
      "screened_pairs" =>
        Enum.count(
          report["analyses"],
          &get_in(&1, ["opportunity_evidence", "refined_visibility_bound"])
        ),
      "window_schedule_sha256" =>
        Base.encode16(
          :crypto.hash(
            :sha256,
            :erlang.term_to_binary(Map.delete(decisions, "requests"), [:deterministic])
          ),
          case: :lower
        ),
      "evaluations" => summary["opportunity_evaluation_count"],
      "decisions_sha256" =>
        Base.encode16(:crypto.hash(:sha256, :erlang.term_to_binary(decisions, [:deterministic])),
          case: :lower
        ),
      "physics_sha256" =>
        Base.encode16(
          :crypto.hash(
            :sha256,
            :erlang.term_to_binary(report["attitude_planning"], [:deterministic])
          ),
          case: :lower
        )
    }
  rescue
    e -> %{"status" => "failed", "reason" => Exception.message(e)}
  end

result =
  if tracer do
    counts = RefinedFleetPathProfile.finish(tracer)
    total = Enum.sum(for {_phase, rules} <- counts, {_rule, n} <- rules, do: n)

    if result["status"] == "completed" and total != result["path_evaluations"],
      do: raise("path trace count disagrees with planner accounting")

    Map.merge(result, %{"path_callbacks" => counts, "traced_path_evaluations" => total})
  else
    result
  end

clocks =
  for mfa <- probes do
    {:call_time, times} = :erlang.trace_info(mfa, :call_time)
    Enum.sum(for {_, _, sec, us} <- times, do: sec * 1000 + us / 1000)
  end

[propagation, discovery, scheduling, replay] = clocks

IO.puts(
  :json.encode(
    Map.merge(result, %{
      "assets" => size,
      "screen" => screen,
      "shared_sun" => shared_sun,
      "limb_intervals" => opts[:limb_intervals] || false,
      "propagation_ms" => propagation,
      "discovery_probe_ms" => discovery,
      "schedule_except_replay_ms" => scheduling,
      "final_resource_replay_ms" => replay,
      "elapsed_ms" => System.monotonic_time(:millisecond) - started
    })
  )
)
