defmodule RefinedFleetMemory do
  @moduledoc false
  use GenServer
  alias Orbital.MissionAnalysis

  alias Orbital.{
    MissionAnalysis.Attitude.Horizon,
    MissionReference.ConstellationBenchmark,
    MissionAnalysis.Resource.Runner
  }

  @phases %{
    {Orbital.MissionReference.ReferenceMission, :prepare, 6} => "trajectory_preparation",
    {Orbital.MissionReference.ReferenceResolution.RefinedScreen, :projectable!, 9} =>
      "screen_preparation",
    {MissionAnalysis.Attitude.Policy, :new!, 2} => "attitude_policy_preparation",
    {MissionAnalysis, :indexed_within_budget?, 6} => "indexed_grid_admission",
    {MissionAnalysis, :analyze_pairs, 10} => "discovery",
    {MissionAnalysis.SparseDiscovery, :run, 10} => "discovery",
    {MissionAnalysis.SparseDiscovery.Worker, :grant, 1} => "admitted_shard",
    {MissionAnalysis, :schedule_selected, 9} => "candidate_scheduling",
    {Horizon, :finish, 6} => "final_horizon",
    {Runner, :finish, 5} => "final_resources",
    {MissionAnalysis.ReportStream, :finish, 4} => "report_publication",
    {MissionAnalysis.ReportStream, :read!, 1} => "report_reconstruction",
    {MissionAnalysis.SparseDiscovery, :run, 11} => "discovery",
    {MissionAnalysis.SparseDiscovery, :run, 12} => "discovery",
    {ConstellationBenchmark, :summarize, 2} => "benchmark_summary"
  }

  # The external deadline can kill the VM before a final report exists. Record
  # coordinator phase transitions without polling process heaps or tracing workers.
  def track_progress(nil), do: nil

  def track_progress(file) do
    owner = self()
    record_phase(file, "preparation")
    tracer = spawn_link(fn -> progress_loop(owner, file, "preparation") end)
    session = :trace.session_create(:refined_fleet_progress, tracer, [])

    for {module, _, _} = mfa <- Map.keys(@phases), Code.ensure_loaded?(module) do
      :trace.function(session, mfa, true, [:local])
    end

    # Capture slot occupancy without copying a trajectory or result into the tracer.
    :trace.function(session, {MissionAnalysis.SparseDiscovery.Worker, :prepared, 1},
      [{[:"$1"], [], [{:message, :"$1"}]}], [:local])
    Code.ensure_loaded!(MissionAnalysis.Admission)
    spec = [{[:retained_bytes, :mission, :bytes, :"$1", :_, :discovery], [], [{:message, :"$1"}]}]
    1 = :trace.function(session, {MissionAnalysis.Admission, :check!, 6}, spec, [:local])
    1 = :trace.process(session, owner, true, [:call, :arity])
    session
  end

  defp progress_loop(owner, file, phase) do
    receive do
      {:trace, ^owner, :call, {MissionAnalysis.SparseDiscovery.Worker, :prepared, 1}, outstanding} ->
        File.write!(file <> ".prepared", "#{System.monotonic_time(:millisecond)} #{outstanding}\n", [:append])
        progress_loop(owner, file, phase)
      {:trace, ^owner, :call, {MissionAnalysis.Admission, :check!, 6}, bytes} ->
        File.write!(file <> ".retained", "#{System.monotonic_time(:millisecond)} #{bytes}\n", [:append])
        progress_loop(owner, file, phase)
      {:trace, ^owner, :call, mfa} ->
        next = Map.fetch!(@phases, mfa)
        if next != phase, do: record_phase(file, next)
        progress_loop(owner, file, next)
    end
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
