# For a fresh, local benchmark VM only. Recompile instrumented copies in memory so
# production workers pay nothing and the timing run contains no comparison probes.
defmodule FirstPlanProfile do
  alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
  alias Orbital.MissionAnalysis.Scheduling.VerifiedFleet

  def start(mode, id) when mode in ["time", "audit", "counts"] do
    :ets.new(__MODULE__, [:named_table, :public])
    previous = Code.compiler_options(ignore_module_conflict: true)

    try do
      instrument(VerifiedFleet, [
        {"      plan.(job, snapshot, proofs)",
         "      FirstPlanProfile.run(plan, job, snapshot, proofs)"}
      ])

      if mode == "counts" do
        instrument(SourceBoundProvider, [
          {"if Process.get(@validated_dataset_key) === {validator, dataset} do",
           """
           FirstPlanProfile.validation(Process.get(@validated_dataset_key), validator, dataset)
           if Process.get(@validated_dataset_key) === {validator, dataset} do
           """},
          {"case Process.get(cache_key) do",
           """
           FirstPlanProfile.compare(:timeline, Process.get(cache_key), dataset)
           case Process.get(cache_key) do
           """}
        ])

        instrument(CachedEnvironment, [
          {"case Process.get(@cache_key) do",
           """
           FirstPlanProfile.compare(:epoch, Process.get(@cache_key), dataset)
           case Process.get(@cache_key) do
           """}
        ])
      end
    after
      Code.compiler_options(previous)
    end

    session = if mode != "counts", do: trace_session()
    :ets.insert(__MODULE__, {:audit, mode == "audit"})
    :ets.insert(__MODULE__, {:config, id, session})
  end

  defp instrument(module, changes) do
    path = to_string(module.module_info(:compile)[:source])

    source =
      Enum.reduce(changes, File.read!(path), fn {before, replacement}, source ->
        [left, right] = String.split(source, before)
        left <> replacement <> right
      end)

    Code.compile_string(source, path)
  end

  defp trace_session do
    session = :trace.session_create(:first_plan, self(), [])

    modules =
      for app <- [
            :orbital_mission_analysis,
            :orbital_reflector,
            :orbital_foundation,
            :orbital_astro
          ],
          module <- Application.spec(app, :modules) do
        Code.ensure_loaded!(module)
        :trace.function(session, {module, :_, :_}, true, [:call_time])
        module
      end

    :ets.insert(__MODULE__, {:modules, modules})
    session
  end

  def run(plan, job, snapshot, proofs) do
    [{:config, id, session}] = :ets.lookup(__MODULE__, :config)

    audit = :ets.lookup_element(__MODULE__, :audit, 2)

    if job.asset.id == id and Map.has_key?(job, :audit_bookings) == audit and
         :ets.insert_new(__MODULE__, {:worker, self()}) do
      if session do
        1 = :trace.process(session, self(), true, [:call])

        try do
          plan.(job, snapshot, proofs)
        after
          :trace.process(session, self(), false, [:call])
        end
      else
        Process.put(__MODULE__, true)

        for {key, term} <- [plan: plan, job: job, snapshot: snapshot, proofs: proofs] do
          :ets.insert(
            __MODULE__,
            {{:capture, key},
             %{
               flat_bytes: :erts_debug.flat_size(term) * :erlang.system_info(:wordsize),
               datasets: copies(term)
             }}
          )
        end

        result = plan.(job, snapshot, proofs)
        for {{__MODULE__, key}, count} <- Process.get(), do: :ets.insert(__MODULE__, {key, count})
        result
      end
    else
      plan.(job, snapshot, proofs)
    end
  end

  # Count each occurrence in the received closure, including nested fun environments.
  defp copies(%SourceBoundProvider.Dataset{}), do: 1
  defp copies(fun) when is_function(fun), do: copies(:erlang.fun_info(fun, :env) |> elem(1))
  defp copies(map) when is_map(map), do: copies(Map.to_list(map))
  defp copies(tuple) when is_tuple(tuple), do: copies(Tuple.to_list(tuple))
  defp copies([h | t]), do: copies(h) + copies(t)
  defp copies(_), do: 0

  def validation(entry, validator, dataset) do
    if Process.get(__MODULE__) do
      kind =
        case entry do
          {^validator, old} -> classify(old, dataset)
          _ -> :cold
        end

      count({:validation, kind, caller()})
    end
  end

  def compare(key, entry, dataset) do
    if key == :epoch and is_nil(entry) do
      key = {:outside, caller()}
      :ets.update_counter(__MODULE__, key, {2, 1}, {key, 0})
    end

    if Process.get(__MODULE__) do
      count({key, if(entry, do: classify(elem(entry, 0), dataset), else: :cold)})
    end
  end

  defp caller do
    {:current_stacktrace, stack} = Process.info(self(), :current_stacktrace)

    case Enum.at(stack, 4) do
      {m, f, a, _} -> {m, f, a}
      nil -> :unknown
    end
  end

  defp classify(a, b) do
    cond do
      :erts_debug.same(a, b) -> :same
      a === b -> :copy
      true -> :mismatch
    end
  end

  defp count(key) do
    k = {__MODULE__, key}
    Process.put(k, Process.get(k, 0) + 1)
  end

  def finish do
    [{:worker, pid}] = :ets.lookup(__MODULE__, :worker)
    [{:config, id, session}] = :ets.lookup(__MODULE__, :config)

    data =
      if session do
        [{:modules, modules}] = :ets.lookup(__MODULE__, :modules)

        rows =
          for module <- modules,
              {:ok, {^module, chunks}} =
                :beam_lib.chunks(elem(:code.get_object_code(module), 1), [:locals, :exports]),
              {name, arity} <- chunks[:locals] ++ chunks[:exports],
              mfa = {module, name, arity},
              {:call_time, times} = :trace.info(session, mfa, :call_time),
              is_list(times),
              {^pid, n, sec, us} <- times do
            %{function: inspect(mfa), calls: n, us: sec * 1_000_000 + us}
          end

        :trace.session_destroy(session)
        true = rows != []
        %{exclusive_us: Enum.sum_by(rows, & &1.us), functions: Enum.sort_by(rows, & &1.us, :desc)}
      else
        Map.new(
          for {key, value} <- :ets.tab2list(__MODULE__), key != :worker, do: {inspect(key), value}
        )
      end

    IO.puts(:stderr, :json.encode(%{asset: id, profile: data}))
    :ets.delete(__MODULE__)
  end
end
