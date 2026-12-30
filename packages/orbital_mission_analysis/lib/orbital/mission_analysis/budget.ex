defmodule Orbital.MissionAnalysis.Budget do
  @moduledoc "Per-planning-invocation callback accounting, including failed trials and an optional shared hard cap."
  @key {__MODULE__, :context}
  @kinds ~w(attitude resource path endpoint)
  def validate!(nil), do: nil

  def validate!(%{"max_evaluations" => n} = c)
      when map_size(c) == 1 and is_integer(n) and n in 1..100_000_000, do: c

  def validate!(_),
    do: raise(ArgumentError, "work_budget requires max_evaluations in 1..100000000")

  def active?, do: Process.get(@key) != nil
  def exhausted?, do: active?() and Process.get(@key).exhausted
  def counts, do: if(active?(), do: Process.get(@key).counts, else: Map.new(@kinds, &{&1, 0}))

  def run(false, _, fun), do: fun.()

  def run(true, budget, fun) do
    previous = Process.get(@key)
    if previous, do: raise(ArgumentError, "nested planning work scopes are unsupported")

    Process.put(@key, %{
      counts: Map.new(@kinds, &{&1, 0}),
      max: if(budget, do: budget["max_evaluations"], else: nil),
      total: 0,
      exhausted: false,
      trials: []
    })

    try do
      result = fun.()
      c = Process.get(@key)

      evidence = %{
        "counts" => c.counts,
        "total_evaluations" => c.total,
        "max_evaluations" => c.max || :null,
        "budget_exhausted" => c.exhausted,
        "trials" => c.trials,
        "scope" =>
          "uncached attitude, resource-step and path-rule callbacks during service trials; endpoint callbacks are separately counted; opportunity generation, propagation and model preparation excluded"
      }

      case result do
        {:ok, a, d, b, r, search} ->
          {:ok, a, d, b, r, Map.put(search || %{}, "work_accounting", evidence)}

        {:error, :planning_work_budget_exhausted} ->
          {:error, {:planning_work_budget_exhausted, evidence}}

        error ->
          error
      end
    after
      Process.delete(@key)
    end
  end

  def with_admission(nil, fun), do: fun.()

  def with_admission(admission, fun) do
    key = {__MODULE__, :admission}
    previous = Process.put(key, {0, admission.replay_evaluations})

    try do
      case fun.() do
        {:ok, report, timings} ->
          {used, _limit} = Process.get(key)
          {:ok, report, Map.put(timings, "replay_evaluations", used)}

        error ->
          error
      end
    after
      if previous, do: Process.put(key, previous), else: Process.delete(key)
    end
  end

  # Worker processes share a mission counter. Permanent increments precede
  # the callback, so a worker exit cannot refund physical work already begun.
  def with_fleet_counters(budget, attitude, nodes, run) do
    remote = Enum.any?(nodes, &(&1 != node()))
    table = if remote, do: :ets.new(:fleet_replay_counts, [:public, :set])

    limits = %{
      "attitude" => attitude.max_evaluations,
      "path" => attitude.path_constraints && attitude.path_constraints.max_evaluations,
      "resource" => attitude.resources && attitude.resources.max_evaluations
    }

    bank =
      if remote do
        {:ok, pid} = __MODULE__.Leases.start_link(table, budget.replay_evaluations, limits)
        pid
      end

    counter =
      if bank,
        do: {:leases, bank},
        else: {node(), :atomics.new(4, []), budget.replay_evaluations, limits}

    try do
      result = run.(counter)

      entries =
        if bank do
          Map.new(:ets.tab2list(table))
        else
          cells = elem(counter, 1)
          Map.new([:mission | Map.keys(limits)], &{&1, :atomics.get(cells, slot(&1))})
        end

      used = Map.get(entries, :mission, 0)
      Process.put({__MODULE__, :admission}, {used, budget.replay_evaluations})

      case result do
        {:bounded_schedule, report, timings} ->
          counts = Map.new(Map.keys(limits), &{&1, Map.get(entries, &1, 0)})
          counts = Map.put(counts, "endpoint", used - Enum.sum(Map.values(counts)))

          {:bounded_schedule, report,
           Map.merge(timings, %{
             "replay_callbacks" => counts,
             "lease_grants" => Map.get(entries, :lease_grants, 0)
           })}

        other ->
          other
      end
    after
      if bank, do: GenServer.stop(bank)
      if table, do: :ets.delete(table)
    end
  end

  def with_worker_counters({:early_replan, counter}, work) do
    with_worker_counters(counter, fn ->
      key = {__MODULE__, :fleet}
      tally = :counters.new(1, [])
      Process.put(key, {:counted, Process.get(key), tally})

      result =
        try do
          work.()
        rescue
          exception -> {:raised, exception, __STACKTRACE__}
        end

      {:early_replan, result, :counters.get(tally, 1)}
    end)
  end

  def with_worker_counters({:leases, bank}, work) do
    wallet = :ets.new(:replay_wallet, [:public, :set])

    try do
      with_worker_counters({:wallet, bank, wallet}, work)
    after
      __MODULE__.Leases.settle(bank, wallet)
      :ets.delete(wallet)
    end
  end

  def with_worker_counters(counter, work) do
    previous = Process.put({__MODULE__, :fleet}, counter)

    try do
      work.()
    after
      if previous,
        do: Process.put({__MODULE__, :fleet}, previous),
        else: Process.delete({__MODULE__, :fleet})
    end
  end

  @doc false
  def timing?, do: Process.get({__MODULE__, :stage_times}) != nil

  def with_stage_times(work) do
    key = {__MODULE__, :stage_times}
    previous = Process.put(key, %{})

    try do
      {work.(), Process.get(key)}
    after
      if previous, do: Process.put(key, previous), else: Process.delete(key)
    end
  end

  def time_stage(name, work) do
    if Process.get({__MODULE__, :stage_times}) do
      started = System.monotonic_time(:microsecond)
      result = work.()
      record_stage(name, started)
      result
    else
      work.()
    end
  end

  def time_screen(name, work) do
    if Process.get({__MODULE__, :stage_times}) do
      start = System.monotonic_time(:microsecond)
      {witness, _} = result = work.()
      outcome = name <> if(witness, do: "_refused", else: "_passed")
      record_stage(outcome, start)
      count_stage(outcome <> "_count")
      result
    else
      work.()
    end
  end

  def count_stage(name, n \\ 1) do
    key = {__MODULE__, :stage_times}
    if times = Process.get(key), do: Process.put(key, Map.update(times, name, n, &(&1 + n)))
  end

  @doc false
  def peak_stage(name, n) do
    key = {__MODULE__, :stage_times}
    if times = Process.get(key), do: Process.put(key, Map.update(times, name, n, &max(&1, n)))
  end

  def record_stage(name, started) do
    key = {__MODULE__, :stage_times}

    if times = Process.get(key) do
      duration = (System.monotonic_time(:microsecond) - started) / 1000
      Process.put(key, Map.update(times, name, duration, &(&1 + duration)))
    end
  end

  defp slot(:mission), do: 1
  defp slot("path"), do: 2
  defp slot("attitude"), do: 3
  defp slot("resource"), do: 4

  # Acquire mission first and release it last. Even a kill between the two
  # operations leaves a conservative total. Never publish an over-limit value.
  defp take(cells, i, limit, n) do
    used = :atomics.get(cells, i)

    cond do
      used + n > limit -> false
      :atomics.compare_exchange(cells, i, used, used + n) == :ok -> true
      true -> take(cells, i, limit, n)
    end
  end

  defp acquire({_, cells, limit, limits}, kind, n) do
    if take(cells, 1, limit, n) do
      max = limits[kind]

      if is_nil(max) or take(cells, slot(kind), max, n) do
        :ok
      else
        :atomics.sub(cells, 1, n)
        {:"#{kind}_evaluations", max}
      end
    else
      {:replay_evaluations, limit}
    end
  end

  @doc false
  def batch_account do
    unless active?() do
      case Process.get({__MODULE__, :fleet}) do
        nil -> if Process.get({__MODULE__, :admission}), do: :coordinator, else: :unlimited
        {owner, _, _, _} = c when owner == node() -> {c, nil}
        {:counted, {owner, _, _, _} = c, tally} when owner == node() -> {c, tally}
        _ -> nil
      end
    end
  end

  @doc false
  def reserve_ticks(:unlimited, ticks, _cost), do: ticks

  # The global planner owns the admission counter in this process. Reserve
  # whole ticks before dispatch. A partial last tick stays on the scalar path
  # so a rejection still names the first callback beyond the limit.
  def reserve_ticks(:coordinator, ticks, cost) do
    key = {__MODULE__, :admission}
    {used, limit} = Process.get(key)
    count = min(ticks, div(limit - used, cost))
    Process.put(key, {used + count * cost, limit})
    count
  end

  def reserve_ticks({{_, cells, limit, limits} = c, tally} = account, ticks, cost) do
    free = limit - :atomics.get(cells, 1)
    max = limits["path"]
    free = if max, do: min(free, max - :atomics.get(cells, 2)), else: free
    n = min(ticks, div(free, cost))

    cond do
      n == 0 ->
        0

      acquire(c, "path", n * cost) == :ok ->
        if tally, do: :counters.add(tally, 1, n * cost)
        n

      true ->
        reserve_ticks(account, n - 1, cost)
    end
  end

  @doc false
  def release_suffix(:unlimited, _), do: :ok

  def release_suffix(:coordinator, n) do
    key = {__MODULE__, :admission}
    {used, limit} = Process.get(key)
    Process.put(key, {used - n, limit})
    :ok
  end

  def release_suffix({{_, cells, _, limits}, tally}, n) do
    if limits["path"], do: :atomics.sub(cells, 2, n)
    :atomics.sub(cells, 1, n)
    if tally, do: :counters.sub(tally, 1, n)
    :ok
  end

  defp charge_worker!(nil, _), do: :ok

  defp charge_worker!({owner, _, _, _} = counter, kind) when owner == node() do
    case acquire(counter, kind, 1) do
      :ok ->
        :ok

      {key, limit} ->
        Orbital.MissionAnalysis.Admission.check!(
          key,
          :mission,
          :evaluations,
          limit + 1,
          limit,
          :replay
        )
    end
  end

  defp charge_worker!({:wallet, bank, wallet}, kind),
    do: __MODULE__.Leases.charge!(bank, wallet, kind)

  defp charge_worker!({:counted, counter, tally}, kind) do
    charge_worker!(counter, kind)
    :counters.add(tally, 1, 1)
  end

  # Pure lookahead may be discarded. Cap it by the process-local accounts
  # without reserving work or changing the order of per-callback fleet charges.
  @doc false
  def lookahead_limit(requested) do
    n =
      case Process.get(@key) do
        %{max: max, total: used} when is_integer(max) -> min(requested, max - used)
        _ -> requested
      end

    case Process.get({__MODULE__, :admission}) do
      {used, limit} -> min(n, limit - used)
      nil -> n
    end
  end

  # The coordinator is the only writer of its admission account. While
  # reserved replay runs, only ordered settlement and inline fallback debit it.
  @doc false
  def replay_gate(required) do
    cond do
      active?() ->
        :work_budget

      Process.get({__MODULE__, :fleet}) != nil ->
        :fleet

      true ->
        case Process.get({__MODULE__, :admission}) do
          {used, limit} when limit - used < required -> :admission
          _ -> :enabled
        end
    end
  end

  @doc false
  def assert_fresh_replay!(limit) do
    unless Process.get({__MODULE__, :admission}) == {0, limit} do
      raise "ordered route reader requires an unused caller replay account with the same limit"
    end
  end

  @doc false
  def settle_replay!(count) do
    :enabled = replay_gate(count)
    key = {__MODULE__, :admission}

    if account = Process.get(key) do
      {used, limit} = account
      Process.put(key, {used + count, limit})
    end

    :ok
  end

  def charge!(kind) when kind in @kinds do
    fleet = Process.get({__MODULE__, :fleet})

    charge_worker!(fleet, kind)

    if entry = is_nil(fleet) && Process.get({__MODULE__, :admission}) do
      {used, limit} = entry

      Orbital.MissionAnalysis.Admission.check!(
        :replay_evaluations,
        :mission,
        :evaluations,
        used + 1,
        limit,
        :replay
      )

      Process.put({__MODULE__, :admission}, {used + 1, limit})
    end

    if active?() do
      c = Process.get(@key)

      if c.max && c.total >= c.max do
        Process.put(@key, %{c | exhausted: true})
        throw(:planning_work_budget_exhausted)
      end

      Process.put(@key, %{c | total: c.total + 1, counts: Map.update!(c.counts, kind, &(&1 + 1))})
    end

    :ok
  end

  def guard(fun) do
    try do
      fun.()
    catch
      :planning_work_budget_exhausted -> {:error, :planning_work_budget_exhausted}
    end
  end

  def trial(order, pins, fun) do
    if active?() do
      before = counts()
      result = guard(fun)
      c = Process.get(@key)
      delta = Map.new(@kinds, fn k -> {k, c.counts[k] - before[k]} end)

      row = %{
        "trial" => length(c.trials) + 1,
        "opportunity_ids" => Enum.map(order, & &1["id"]),
        "reservations" =>
          Enum.map(pins, &Map.take(&1, ~w(request_id asset_id starts_at_s ends_at_s))),
        "counts" => delta,
        "total_evaluations_after" => c.total,
        "outcome" => if(match?({:ok, _, _, _, _}, result), do: "returned", else: "failed"),
        "failure" => if(match?({:error, _}, result), do: inspect(elem(result, 1)), else: :null)
      }

      Process.put(@key, %{c | trials: c.trials ++ [row]})
      result
    else
      fun.()
    end
  end
end
