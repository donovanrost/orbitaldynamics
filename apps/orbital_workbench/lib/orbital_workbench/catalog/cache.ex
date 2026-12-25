defmodule OrbitalWorkbench.Catalog.Cache do
  @moduledoc "Bounded content-addressed cache. Database pointers are always read in the caller's transaction."
  use GenServer
  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  @impl true
  def init(_) do
    :ets.new(__MODULE__, [:named_table, :public, read_concurrency: true])
    {:ok, %{}}
  end

  def fetch(group, key, fun) do
    if :ets.whereis(__MODULE__) == :undefined, do: fun.(), else: cached(group, key, fun)
  end

  def lookup(group, key) do
    case :ets.lookup(__MODULE__, {group, key}) do
      [{_, value}] -> {:ok, value}
      [] -> :miss
    end
  end

  defp cached(group, key, fun) do
    case lookup(group, key) do
      {:ok, value} ->
        value

      :miss ->
        value = fun.()
        GenServer.call(__MODULE__, {:put, group, key, value})
        value
    end
  end

  @impl true
  def handle_call({:put, group, key, value}, _, state) do
    limit =
      case group do
        g when g in [:snapshot, :parts] -> 2
        g when g in [:component, :inspector] -> 256
        _ -> 128
      end

    index = Map.get(state, group, 0)
    slot = {:slot, group, index}

    case :ets.lookup(__MODULE__, slot) do
      [{_, old}] -> :ets.delete(__MODULE__, {group, old})
      [] -> :ok
    end

    :ets.insert(__MODULE__, [{slot, key}, {{group, key}, value}])
    {:reply, :ok, Map.put(state, group, rem(index + 1, limit))}
  end
end
