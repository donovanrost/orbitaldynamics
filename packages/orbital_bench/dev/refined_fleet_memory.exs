defmodule RefinedFleetMemory do
  @moduledoc false
  use GenServer
  alias Orbital.MissionAnalysis
  alias Orbital.{MissionAnalysis.Attitude.Horizon, MissionReference.ConstellationBenchmark, MissionAnalysis.Resource.Runner}

  @phases %{
    {MissionAnalysis, :analyze_pairs, 10} => "discovery",
    {MissionAnalysis.SparseDiscovery, :run, 9} => "discovery",
    {MissionAnalysis, :schedule_selected, 9} => "candidate_scheduling",
    {Horizon, :finish, 6} => "final_horizon",
    {Runner, :finish, 5} => "final_resources",
    {MissionAnalysis, :attach_opportunity_evidence, 3} => "report_assembly",
    {ConstellationBenchmark, :summarize, 2} => "benchmark_summary"
  }

  def start do
    {:ok, pid} = GenServer.start_link(__MODULE__, [])
    session = :trace.session_create(:refined_fleet_memory, pid, [])

    for {module, _, _} = mfa <- Map.keys(@phases) do
      Code.ensure_loaded!(module)
      1 = :trace.function(session, mfa, true, [:local])
    end

    1 = :trace.process(session, self(), true, [:call, :arity])
    {session, pid}
  end

  def phase(nil, _name), do: :ok
  def phase({_session, pid}, name), do: GenServer.call(pid, {:phase, name})

  def finish({session, pid}) do
    :trace.session_destroy(session)
    GenServer.call(pid, :finish)
  end

  @impl true
  def init(_) do
    send(self(), :sample)
    {:ok, {"preparation", %{}}}
  end

  @impl true
  def handle_info(:sample, state) do
    next = sample(state)
    Process.send_after(self(), :sample, 100)
    {:noreply, next}
  end

  def handle_info({:trace, _, :call, mfa}, state),
    do: {:noreply, switch(state, Map.fetch!(@phases, mfa))}

  @impl true
  def handle_call({:phase, name}, _, state), do: {:reply, :ok, switch(state, name)}

  def handle_call(:finish, _, state) do
    {_, peaks} = sample(state)
    {:stop, :normal, peaks, state}
  end

  defp switch({name, _} = state, name), do: state
  defp switch({_old, peaks}, name), do: sample({name, peaks})

  defp sample({phase, peaks}) do
    {rss, 0} = System.cmd("ps", ["-o", "rss=", "-p", System.pid()])
    bytes = String.to_integer(String.trim(rss)) * 1024
    {phase, Map.update(peaks, phase, bytes, &max(&1, bytes))}
  end
end
