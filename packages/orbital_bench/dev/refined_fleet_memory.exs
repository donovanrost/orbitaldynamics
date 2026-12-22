Code.require_file("refined_fleet_journal.exs", __DIR__)

defmodule RefinedFleetMemory do
  @moduledoc false
  use GenServer
  alias Orbital.MissionAnalysis

  alias Orbital.{
    MissionAnalysis.Attitude.Horizon,
    MissionReference.ConstellationBenchmark,
    MissionAnalysis.Resource.Runner
  }

  alias MissionAnalysis.Attitude.Evaluator

  @phases %{
    {Orbital.MissionReference.Attitude.Reference, :run_profiled, 3} => "planner_setup",
    {MissionAnalysis, :scheduling_inputs, 5} => "route_selection",
    {Orbital.MissionReference.ReferenceMission, :prepare, 8} => "trajectory_preparation",
    {Orbital.MissionReference.ReferenceResolution.RefinedScreen, :projectable!, 10} =>
      "screen_preparation",
    {MissionAnalysis.Attitude.Policy, :new!, 2} => "attitude_policy_preparation",
    {MissionAnalysis, :indexed_within_budget?, 6} => "indexed_grid_admission",
    {MissionAnalysis, :analyze_pairs, 10} => "discovery",
    {MissionAnalysis.SparseDiscovery, :run, 10} => "discovery",
    {MissionAnalysis.SparseDiscovery.Worker, :grant, 1} => "admitted_shard",
    {MissionAnalysis, :schedule_selected, 9} => "candidate_scheduling",
    {Evaluator, :final_transitions, 5} => "final_transitions",
    {Horizon, :finish, 6} => "final_horizon",
    {Runner, :finish, 5} => "final_resources",
    {MissionAnalysis.ReportStream, :finish, 4} => "report_publication",
    {MissionAnalysis.ReportStream.Directory, :publish_shards, 6} => "opportunity_shards",
    {MissionAnalysis.ReportStream, :read!, 1} => "report_reconstruction",
    {MissionAnalysis.SparseDiscovery, :run, 11} => "discovery",
    {MissionAnalysis.SparseDiscovery, :run, 12} => "discovery",
    {ConstellationBenchmark, :summarize, 2} => "benchmark_summary"
  }

  # The external deadline can kill the VM before a final report exists. Record
  # coordinator phase transitions without polling process heaps or tracing workers.
  def track_progress(nil, nil), do: nil

  def track_progress(nil, journal), do: track_progress(journal <> ".phase", journal)

  def track_progress(file, journal) do
    owner = self()
    record_phase(file, "preparation")

    tracer =
      spawn_link(fn ->
        session = receive do
          {:session, session} -> session
        end
        initial = %{
          session: session,
          journal: RefinedFleetJournal.start(journal),
          total: 0,
          evaluated: 0,
          selected: 0,
          failures: %{},
          resource_assessments: 0,
          active_assessment: nil,
          horizon_started: nil,
          resource_by_timeline_length: %{}
        }
        RefinedFleetJournal.snapshot(initial, "preparation", session)
        progress_loop(owner, file, "preparation", initial)
      end)

    session = :trace.session_create(:refined_fleet_progress, tracer, [])

    for {module, _, _} = mfa <- Map.keys(@phases), Code.ensure_loaded?(module) do
      :trace.function(session, mfa, true, [:local])
    end

    # Trace only scalar summaries. A fit return includes the planner cache.
    Code.ensure_loaded!(Evaluator)

    proposal_count = [
      {[:_, {:feedback, :_, :_, :_}, :_, :_, :_, :_, :_], [], [{:message, 0}]},
      {[:_, :"$1", :_, :_, :_, :_, :_], [], [{:message, {:length, :"$1"}}]}
    ]

    1 = :trace.function(session, {Evaluator, :proposals, 10}, true, [:local])
    1 = :trace.function(session, {Evaluator, :evaluate_candidates, 7}, proposal_count, [:local])

    failures =
      for scope <- ~w(incoming activity outgoing terminal),
          status <- ~w(unknown violated) do
        head = %{
          "attempts" => [
            %{"reason" => :"$2", "path_checks" => %{scope => %{"status" => status}}} | :_
          ]
        }

        {[:_, :"$1", head], [], [{:message, {{:"$1", :"$2", scope}}}]}
      end

    screened = %{"attempts" => [%{"route_screen" => %{"scope" => "incoming", "rule_id" => :"$1"}}]}
    failures =
      [{[:_, :_, screened], [], [{:message, {{"screened", :"$1", "route"}}}]}] ++
      failures ++
        [
          {[:_, :"$1", %{"attempts" => [%{"reason" => :"$2"} | :_]}], [],
           [{:message, {{:"$1", :"$2", ""}}}]},
          {[:_, :"$1", :_], [], [{:message, {{:"$1", "", ""}}}]}
        ]

    1 = :trace.function(session, {Evaluator, :proposal_decision, 3}, failures, [:local])
    timeline_length = [{[:_, :"$1", :_, :_, :_, :_], [], [{:message, {:length, :"$1"}}]}]
    1 = :trace.function(session, {Runner, :assess, 6}, timeline_length, [:local])
    1 = :trace.function(session, {Runner, :brief, 1}, true, [:local])
    Code.ensure_loaded!(MissionAnalysis.Support.Lookahead)
    :trace.function(session, {MissionAnalysis.Support.Lookahead, :record, 4},
      [{[:"$1", :"$2", :"$3", :"$4"], [], [{:message, {{:"$1", :"$2", :"$3", :"$4"}}}]}], [:local])
    :trace.function(session, {Runner, :settle, 6},
      [{[:_, :"$1", :_, :_, :_, {:booked, :_, :_, :_}], [], [{:message, {:length, :"$1"}}]}], [:local])

    # Trace scalar endpoints to time final checks separately for idle and booked assets.
    1 = :trace.function(session, {Horizon, :finish_asset, 6}, true, [:local])
    Code.ensure_loaded!(MissionAnalysis.VerificationEvidence)

    1 =
      :trace.function(
        session,
        {MissionAnalysis.VerificationEvidence, :retain, 4},
        [
          {[:_, "resource_feasibility", :"$1", %{"status" => :"$2"}], [], [{:message, {{:resource, :"$1", :"$2"}}}]},
          {[:_, "horizon_coverage", :"$1", %{"scheduled_activity_count" => :"$2", "status" => :"$3"}], [],
           [{:message, {{:"$1", :"$2", :"$3"}}}]}
        ],
        [:local]
      )

    # Capture slot occupancy without copying a trajectory or result into the tracer.
    :trace.function(
      session,
      {MissionAnalysis.SparseDiscovery.Worker, :prepared, 1},
      [{[:"$1"], [], [{:message, :"$1"}]}],
      [:local]
    )

    Code.ensure_loaded!(MissionAnalysis.Admission)
    spec = [{[:retained_bytes, :mission, :bytes, :"$1", :_, :discovery], [], [{:message, :"$1"}]}]
    1 = :trace.function(session, {MissionAnalysis.Admission, :check!, 6}, spec, [:local])
    shards = if journal, do: RefinedFleetJournal.install(session, tracer)
    send(tracer, {:session, session})
    1 = :trace.process(session, owner, true, [:call, :arity, :monotonic_timestamp])
    {session, shards, tracer}
  end

  def trace_routes(nil, work), do: work.()

  def trace_routes({session, _, _}, work) do
    attach = fn pid -> :trace.process(session, pid, true, [:call, :arity, :monotonic_timestamp]) end
    MissionAnalysis.OpportunityPartitions.Frontier.with_observer(attach, work)
  end

  def demand({_, shards, tracer}, %{sites: sites}) when not is_nil(shards) do
    send(tracer, {:demand, Enum.sum(for {_, site} <- sites, do: site["service"]["seconds"])})
  end

  def demand(_, _), do: :ok

  def stop_progress({session, shards, tracer}) do
    for active <- [session, shards], active do
      ref = :trace.delivered(active, :all)
      receive do
        {:trace_delivered, :all, ^ref} -> :ok
      end
    end
    send(tracer, :finish)
    receive do
      {:finished, ^tracer} -> :ok
    end
    if shards, do: :trace.session_destroy(shards)
    :trace.session_destroy(session)
  end

  defp journal(stats, event) do
    %{stats | journal: RefinedFleetJournal.event(stats.journal, event)}
  end

  defp progress_loop(owner, file, phase, stats) do
    receive do
      {:demand, seconds} ->
        progress_loop(owner, file, phase, journal(stats, {:demand, seconds}))

      :finish ->
        RefinedFleetJournal.snapshot(stats, "finished", stats.session)
        send(owner, {:finished, self()})

      :journal ->
        RefinedFleetJournal.snapshot(stats, phase, stats.session)
        Process.send_after(self(), :journal, 30_000)
        progress_loop(owner, file, phase, stats)

      {:trace_ts, pid, :call, {MissionAnalysis.OpportunityPartitions, :group, 2} = mfa, id, stamp} ->
        event = {:call, pid, mfa, {id, stats.selected, stats.evaluated, stats.journal.physical}, stamp}
        progress_loop(owner, file, phase, journal(stats, event))

      {:trace_ts, pid, :call, {_, function, _} = mfa, value, stamp} when function in [:observe, :fixed_starts] ->
        progress_loop(owner, file, phase, journal(stats, {:call, pid, mfa, value, stamp}))

      {:trace_ts, pid, :call, {_, :shard, 6} = mfa, stamp} ->
        progress_loop(owner, file, phase, journal(stats, {:call, pid, mfa, stamp}))

      {:trace_ts, pid, :return_from, {_, :shard, 6} = mfa, result, stamp} ->
        progress_loop(owner, file, phase, journal(stats, {:return_from, pid, mfa, result, stamp}))

      {:trace_ts, ^owner, :call, {MissionAnalysis.SparseDiscovery.Worker, :prepared, 1}, outstanding, _stamp} ->
        File.write!(
          file <> ".prepared",
          "#{System.monotonic_time(:millisecond)} #{outstanding}\n",
          [:append]
        )

        progress_loop(owner, file, phase, journal(stats, :prepared))

      {:trace_ts, ^owner, :call, {MissionAnalysis.Admission, :check!, 6}, bytes, _stamp} ->
        File.write!(file <> ".retained", "#{System.monotonic_time(:millisecond)} #{bytes}\n", [
          :append
        ])

        progress_loop(owner, file, phase, stats)

      {:trace_ts, _, :call, {Evaluator, :proposals, 10}, stamp} ->
        stats = stats |> Map.put(:start_ms, System.monotonic_time(:millisecond)) |> Map.put(:previous_stamp, stamp)
        progress_loop(owner, file, phase, stats)

      {:trace_ts, ^owner, :call, {Evaluator, :evaluate_candidates, 7}, total, stamp} ->
        stats = %{stats | total: total}
          |> Map.put_new(:start_ms, System.monotonic_time(:millisecond))
          |> Map.put_new(:previous_stamp, stamp)
        RefinedFleetJournal.snapshot(stats, "physical_verification", stats.session)
        record_phase(file, "physical_verification")
        snapshot(owner, file, stats)
        Process.send_after(self(), :snapshot, 10_000)
        progress_loop(owner, file, "physical_verification", stats)

      {:trace_ts, _pid, :call, {Evaluator, :proposal_decision, 3}, {reason, first, scope}, stamp} ->
        # Consecutive coordinator decisions include all rejected candidates
        # and retries. The first interval also includes evaluator setup.
        us = System.convert_time_unit(stamp - stats.previous_stamp, :native, :microsecond)
        File.write!(file <> ".proposals", [Integer.to_string(us), " ", reason, "\n"], [:append])
        stats = journal(stats, {:decision, reason})
        stats = %{stats | evaluated: stats.evaluated + 1, previous_stamp: stamp}

        stats =
          if reason == "selected" do
            %{stats | selected: stats.selected + 1}
          else
            key = Enum.reject([scope, first, reason], &(&1 == "")) |> Enum.join(" / ")
            update_in(stats.failures, &Map.update(&1, key, 1, fn n -> n + 1 end))
          end

        progress_loop(owner, file, phase, stats)

      {:trace_ts, ^owner, :call, {MissionAnalysis.Support.Lookahead, :record, 4},
       {id, kind, start, us}, _} ->
        row = %{asset_id: id, kind: kind, start_us: start, elapsed_us: us, stop_us: start + us}
        suffix = if kind == :horizon, do: ".certificates", else: ".workers"
        File.write!(file <> suffix, [:json.encode(row), "\n"], [:append])
        progress_loop(owner, file, phase, stats)

      {:trace_ts, ^owner, :call, {Runner, :settle, 6}, n, stamp} when is_integer(n) ->
        progress_loop(owner, file, phase, %{stats | active_assessment: {Integer.to_string(n), stamp}})

      {:trace_ts, _pid, :call, {Runner, :assess, 6}, n, stamp} ->
        progress_loop(owner, file, phase, %{
          stats
          | resource_assessments: stats.resource_assessments + 1,
            active_assessment: {Integer.to_string(n), stamp}
        })

      {:trace_ts, ^owner, :call, {Horizon, :finish_asset, 6}, stamp} ->
        progress_loop(owner, file, phase, %{stats | horizon_started: stamp})

      {:trace_ts, ^owner, :call, {MissionAnalysis.VerificationEvidence, :retain, 4}, {id, count, status}, stamp}
      when is_integer(stats.horizon_started) ->
        elapsed = System.convert_time_unit(stamp - stats.horizon_started, :native, :microsecond)
        row = %{asset_id: id, activities: count, elapsed_us: elapsed}
        File.write!(file <> ".horizon", [:json.encode(row), "\n"], [:append])
        progress_loop(owner, file, phase, journal(%{stats | horizon_started: nil}, {:horizon, status}))

      {:trace_ts, ^owner, :call, {MissionAnalysis.VerificationEvidence, :retain, 4}, {:resource, id, status}, stamp} ->
        case stats.active_assessment do
          {length, start} when phase == "final_resources" ->
            row = %{
              asset_id: id,
              activities: String.to_integer(length),
              elapsed_us: System.convert_time_unit(stamp - start, :native, :microsecond)
            }

            File.write!(file <> ".resources", [:json.encode(row), "\n"], [:append])

          _ ->
            :ok
        end

        progress_loop(owner, file, phase, journal(%{stats | active_assessment: nil}, {:resource, status}))

      {:trace_ts, _pid, :call, {Runner, :brief, 1}, stamp} ->
        stats =
          case stats.active_assessment do
            {length, start} ->
              us = System.convert_time_unit(stamp - start, :native, :microsecond)

              groups =
                Map.update(
                  stats.resource_by_timeline_length,
                  length,
                  %{count: 1, us: us},
                  fn row ->
                    %{count: row.count + 1, us: row.us + us}
                  end
                )

              %{stats | active_assessment: nil, resource_by_timeline_length: groups}

            nil ->
              stats
          end

        progress_loop(owner, file, phase, stats)

      :snapshot ->
        if phase == "physical_verification" do
          snapshot(owner, file, stats)
          Process.send_after(self(), :snapshot, 10_000)
        end

        progress_loop(owner, file, phase, stats)

      {:trace_ts, ^owner, :call, mfa, _stamp} ->
        if phase == "physical_verification", do: snapshot(owner, file, stats)
        next = Map.fetch!(@phases, mfa)
        if next != phase do
          record_phase(file, next)
          RefinedFleetJournal.snapshot(stats, next, stats.session)
        end
        progress_loop(owner, file, next, stats)
    end
  end

  defp snapshot(owner, file, stats) do
    key = {:dictionary, {MissionAnalysis.Budget, :admission}}

    count =
      case :erlang.process_info(owner, key) do
        {^key, {used, _limit}} -> used
        _ -> :null
      end

    report =
      Map.merge(Map.drop(stats, [:start_ms, :previous_stamp, :active_assessment, :session, :journal]), %{
        total: max(stats.total, stats.evaluated),
        rejected: stats.evaluated - stats.selected,
        elapsed_ms: System.monotonic_time(:millisecond) - stats.start_ms,
        replay_callbacks: count
      })

    File.write!(file <> ".schedule.new", :json.encode(report))
    File.rename!(file <> ".schedule.new", file <> ".schedule")
  end

  def record_output_phase(phase) do
    if file = System.get_env("ORBITAL_FLEET_PROGRESS_FILE"), do: record_phase(file, phase)
  end

  defp record_phase(file, phase) do
    File.write!(file <> ".new", phase)
    File.rename!(file <> ".new", file)

    File.write!(file <> ".timeline", "#{System.monotonic_time(:millisecond)} #{phase}\n", [
      :append
    ])
  end

  def start do
    {:ok, pid} = GenServer.start_link(__MODULE__, self())
    session = :trace.session_create(:refined_fleet_memory, pid, [])

    for {module, _, _} = mfa <- Map.keys(@phases), Code.ensure_loaded?(module) do
      :trace.function(session, mfa, true, [:local])
    end

    1 = :trace.function(session, {MissionAnalysis, :analyze_assets, 5}, true, [:local])
    1 = :trace.process(session, self(), true, [:call, :arity, :set_on_spawn])
    {session, pid}
  end

  def phase(nil, _name), do: :ok
  def phase({_session, pid}, name), do: GenServer.call(pid, {:phase, name})

  def finish({session, pid}) do
    :trace.session_destroy(session)
    GenServer.call(pid, :finish)
  end

  @impl true
  def init(owner) do
    send(self(), :sample)
    {:ok, {"preparation", %{rss: %{}, coordinator: %{}, workers: %{}}, owner, MapSet.new()}}
  end

  @impl true
  def handle_info(:sample, state) do
    next = sample(state)
    Process.send_after(self(), :sample, 100)
    {:noreply, next}
  end

  def handle_info(
        {:trace, pid, :call, {MissionAnalysis, :analyze_assets, 5}},
        {phase, peaks, owner, workers}
      ) do
    workers = if pid == owner, do: workers, else: MapSet.put(workers, pid)
    {:noreply, {phase, peaks, owner, workers}}
  end

  def handle_info({:trace, owner, :call, mfa}, {_, _, owner, _} = state),
    do: {:noreply, switch(state, Map.fetch!(@phases, mfa))}

  def handle_info({:trace, _, :call, _}, state), do: {:noreply, state}

  @impl true
  def handle_call({:phase, name}, _, state), do: {:reply, :ok, switch(state, name)}

  def handle_call(:finish, _, state) do
    {_, peaks, _, _} = sample(state)
    {:stop, :normal, peaks, state}
  end

  defp switch({name, _, _, _} = state, name), do: state
  defp switch({_old, peaks, owner, workers}, name), do: sample({name, peaks, owner, workers})

  defp sample({phase, peaks, owner, workers}) do
    {rss, 0} = System.cmd("ps", ["-o", "rss=", "-p", System.pid()])
    bytes = String.to_integer(String.trim(rss)) * 1024
    {:memory, heap} = Process.info(owner, :memory)

    {live, worker_bytes} =
      Enum.reduce(workers, {MapSet.new(), 0}, fn pid, {live, bytes} ->
        case Process.info(pid, :memory) do
          {:memory, n} -> {MapSet.put(live, pid), bytes + n}
          nil -> {live, bytes}
        end
      end)

    {phase,
     %{
       workers: Map.update(peaks.workers, phase, worker_bytes, &max(&1, worker_bytes)),
       rss: Map.update(peaks.rss, phase, bytes, &max(&1, bytes)),
       coordinator: Map.update(peaks.coordinator, phase, heap, &max(&1, heap))
     }, owner, live}
  end
end
