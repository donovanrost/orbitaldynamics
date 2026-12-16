defmodule Orbital.MissionAnalysis.Support.ReplayCache do
  @moduledoc false
  # Owned by one asset worker for one immutable prepared job. A miss after eviction
  # only repeats verification. Failure to fit a proof never changes its verdict.
  @limit 4 * 1024 * 1024
  def run(false, work), do: work.()

  def run(true, work) do
    previous = Process.put(__MODULE__, %{entries: %{}, bytes: 0, counts: %{}})

    try do
      result = work.()

      case result do
        {:ok, a, d, b, r, report} ->
          counts = Process.get(__MODULE__).counts
          {:ok, a, d, b, r, Map.update!(report, "timings_ms", &Map.merge(&1, counts))}

        other ->
          other
      end
    after
      if previous, do: Process.put(__MODULE__, previous), else: Process.delete(__MODULE__)
    end
  end

  def without_reuse(work) do
    previous = Process.delete(__MODULE__)

    try do
      work.()
    after
      if previous, do: Process.put(__MODULE__, previous)
    end
  end

  # Job-local, immutable inputs. Unlike route proofs these do not grow with
  # search effort and should not be evicted when the route cache fills.
  def prepare(key, work) do
    case Process.get(__MODULE__) do
      nil ->
        work.()

      %{^key => value} ->
        value

      data ->
        value = work.()
        Process.put(__MODULE__, Map.put(data, key, value))
        value
    end
  end

  def active?, do: Process.get(__MODULE__) != nil
  def digest(term), do: :crypto.hash(:sha256, :erlang.term_to_binary(term, [:deterministic]))

  def fetch(kind, key) do
    data = Process.get(__MODULE__)
    result = Map.fetch(data.entries, {kind, key})
    name = kind <> if(result == :error, do: "_misses", else: "_hits")
    Process.put(__MODULE__, %{data | counts: Map.update(data.counts, name, 1, &(&1 + 1))})
    result
  end

  def store(kind, key, value) do
    data = Process.get(__MODULE__)
    bytes = :erlang.external_size({key, value})

    if bytes <= @limit do
      data = if data.bytes + bytes > @limit, do: %{data | entries: %{}, bytes: 0}, else: data

      Process.put(__MODULE__, %{
        data
        | entries: Map.put(data.entries, {kind, key}, value),
          bytes: data.bytes + bytes
      })
    end

    value
  end
end
