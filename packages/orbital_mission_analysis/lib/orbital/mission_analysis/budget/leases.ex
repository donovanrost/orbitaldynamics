defmodule Orbital.MissionAnalysis.Budget.Leases do
  @moduledoc false
  use GenServer
  alias Orbital.MissionAnalysis.Admission
  @block 1024

  def start_link(table, total, limits),
    do: GenServer.start_link(__MODULE__, {table, total, limits})

  def init({table, total, limits}),
    do: {:ok, %{table: table, total: total, limits: limits, workers: %{}}}

  def charge!(bank, wallet, kind) do
    case :ets.update_counter(wallet, kind, {2, -1, -1, -1}, {kind, 0}) do
      n when n >= 0 ->
        :ok

      _ ->
        case GenServer.call(bank, {:grant, self(), wallet, kind}, :infinity) do
          :ok -> :ok
          {:full, key, n} -> Admission.check!(key, :mission, :evaluations, n + 1, n, :replay)
        end
    end
  end

  def settle(bank, wallet), do: GenServer.call(bank, {:settle, self(), wallet}, :infinity)

  def handle_call({:grant, pid, wallet, kind}, _, state) do
    workers = Map.put_new_lazy(state.workers, pid, fn -> {wallet, Process.monitor(pid)} end)
    state = %{state | workers: workers}
    # A reservation can be temporarily unavailable even when the mission has
    # actual callback credits left. Recall unspent credits before rejecting.
    if free(state, kind) == 0 do
      Enum.each(workers, fn {owner, {w, _}} -> reclaim(state, owner, w) end)
    end

    case free(state, kind) do
      0 ->
        limit = state.limits[kind]

        reply =
          if read(state, :mission) == state.total,
            do: {:full, :replay_evaluations, state.total},
            else: {:full, :"#{kind}_evaluations", limit}

        {:reply, reply, state}

      available ->
        grant = min(@block, available)
        :ets.update_counter(state.table, :mission, {2, grant}, {:mission, 0})
        :ets.update_counter(state.table, kind, {2, grant}, {kind, 0})
        :ets.update_counter(state.table, :lease_grants, {2, 1}, {:lease_grants, 0})
        # One credit pays for the waiting call; only the surplus can be recalled.
        on_owner(pid, :insert, [wallet, {kind, grant - 1}])
        {:reply, :ok, state}
    end
  end

  def handle_call({:settle, pid, wallet}, _, state) do
    case Map.pop(state.workers, pid) do
      {nil, _} ->
        {:reply, :ok, state}

      {{^wallet, ref}, workers} ->
        reclaim(state, pid, wallet)
        Process.demonitor(ref, [:flush])
        {:reply, :ok, %{state | workers: workers}}
    end
  end

  def handle_info({:DOWN, _, :process, pid, _}, state),
    do: {:noreply, %{state | workers: Map.delete(state.workers, pid)}}

  defp read(state, key), do: :ets.lookup_element(state.table, key, 2, 0)

  defp free(state, kind),
    do:
      min(
        state.total - read(state, :mission),
        (state.limits[kind] || state.total) - read(state, kind)
      )

  defp reclaim(state, owner, wallet) do
    for kind <- ["path", "attitude", "resource", "endpoint"] do
      case on_owner(owner, :take, [wallet, kind]) do
        [{^kind, n}] when n > 0 ->
          :ets.update_counter(state.table, :mission, {2, -n})
          :ets.update_counter(state.table, kind, {2, -n})

        _ ->
          :ok
      end
    end
  end

  # Atomic take and debit share the same node-local ETS entry. A vanished
  # wallet forfeits its outstanding credits; they can never be issued twice.
  defp on_owner(pid, operation, args) do
    if node(pid) == node(),
      do: apply(:ets, operation, args),
      else: :erpc.call(node(pid), :ets, operation, args)
  catch
    :error, :badarg -> :lost
    :error, {:exception, :badarg, _} -> :lost
    :error, {:erpc, _} -> :lost
  end
end
