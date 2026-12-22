defmodule RefinedFleetJournal do
  @moduledoc false
  alias Orbital.MissionAnalysis.{
    OpportunityPartitions,
    Scheduling.SharedDemand,
    SparseDiscovery.Worker
  }

  alias Orbital.MissionAnalysis.ReportStream.Directory

  @native {Orbital.Reflector.Models.Illumination.Search, :decode, 6}
  @reference {Orbital.MissionAnalysis.Opportunity.Runner, :search, 10}
  @shard {Directory, :shard, 6}

  def install(session, tracer) do
    for {mod, _, _} = mfa <- [@native, @reference] do
      Code.ensure_loaded!(mod)
      1 = :trace.function(session, mfa, true, [:call_count])
    end

    # Select counters at the source. Never send the store or the candidate list.
    acc = %{batches: :"$1", busy_us: :"$2", partitions: %{bytes: :"$3"}}

    for {{mod, _, _} = mfa, args, value} <- [
          {{Worker, :observe, 2}, [:_, acc], {{:"$1", :"$2", :"$3"}}},
          {{OpportunityPartitions, :group, 2}, [:_, {:"$1", :_, :_, :_}], :"$1"},
          {{SharedDemand, :fixed_starts, 2}, [:"$1", :_], {:length, :"$1"}}
        ] do
      Code.ensure_loaded!(mod)
      1 = :trace.function(session, mfa, [{args, [], [{:message, value}]}], [:local])
    end

    # The shard returns just its small manifest descriptor. Isolate worker tracing
    # from the coordinator's session so no other worker calls are copied.
    shards = :trace.session_create(:fleet_shards, tracer, [])
    1 = :trace.function(shards, @shard, [{:_, [], [{:return_trace}]}], [:local])
    :trace.process(shards, :new, true, [:call, :arity, :monotonic_timestamp])
    shards
  end

  def start(nil), do: nil

  def start(file) do
    Process.send_after(self(), :journal, 30_000)

    %{
      file: file,
      prepared: 0,
      discovered: 0,
      busy_us: 0,
      opportunity_bytes: 0,
      routes: 0,
      shortlisted: 0,
      physical: 0,
      demand_s: :null,
      horizons: 0,
      resources: 0,
      supported_horizons: 0,
      supported_resources: 0,
      shards: 0,
      shard_bytes: 0,
      shard_us: 0,
      starts: %{}
    }
  end

  def event(nil, _event), do: nil
  def event(j, {:demand, seconds}), do: %{j | demand_s: seconds}

  def event(j, {:decision, reason})
      when reason in ~w(screened insufficient_resource_budget undeclared_resource_budget), do: j

  def event(j, {:decision, _}), do: %{j | physical: j.physical + 1}
  def event(j, :prepared), do: %{j | prepared: j.prepared + 1}

  def event(j, {:horizon, status}),
    do: %{
      j
      | horizons: j.horizons + 1,
        supported_horizons: j.supported_horizons + if(status == "supported", do: 1, else: 0)
    }

  def event(j, {:resource, status}),
    do: %{
      j
      | resources: j.resources + 1,
        supported_resources: j.supported_resources + if(status == "supported", do: 1, else: 0)
    }

  def event(j, {:call, _, {Worker, :observe, 2}, {n, busy, bytes}, _}),
    do: %{j | discovered: n, busy_us: busy, opportunity_bytes: bytes}

  def event(
        j,
        {:call, _, {OpportunityPartitions, :group, 2}, {id, selected, evaluated, physical}, stamp}
      ) do
    write(j, %{
      event: "route",
      asset: id,
      bookings: selected,
      decisions: evaluated,
      physical: physical,
      remaining_s: remaining(j, selected),
      completed_routes: j.routes,
      time_us: micros(stamp)
    })

    %{j | routes: j.routes + 1}
  end

  def event(j, {:call, _, {SharedDemand, :fixed_starts, 2}, n, stamp}) do
    write(j, %{event: "shortlist", candidates: n, time_us: micros(stamp)})
    %{j | shortlisted: j.shortlisted + n}
  end

  def event(j, {:call, pid, @shard, stamp}), do: put_in(j.starts[pid], stamp)

  def event(j, {:return_from, pid, @shard, descriptor, stamp}) do
    {start, starts} = Map.pop!(j.starts, pid)

    %{
      j
      | starts: starts,
        shards: j.shards + 1,
        shard_bytes: j.shard_bytes + descriptor["bytes"],
        shard_us: j.shard_us + micros(stamp - start)
    }
  end

  def snapshot(%{journal: nil}, _, _), do: :ok

  def snapshot(%{journal: j} = stats, phase, session) do
    calls = fn mfa -> elem(:trace.info(session, mfa, :call_count), 1) end
    memory = Map.new(:erlang.memory([:total, :processes, :binary, :ets]))

    write(
      j,
      Map.merge(Map.drop(j, [:starts, :file]), %{
        event: "progress",
        phase: phase,
        time_us: System.monotonic_time(:microsecond),
        unix_us: System.system_time(:microsecond),
        memory: memory,
        tentative_selections: stats.selected,
        decisions: stats.evaluated,
        # Failed sets roll back and simultaneous members share one credit.
        remaining_s: :null,
        trajectory_bytes: trajectory_bytes(),
        native_pairs: calls.(@native),
        reference_pairs: calls.(@reference)
      })
    )
  end

  # The fleet-day fixture consumes one 20-second booking at a time.
  defp remaining(%{demand_s: seconds}, n) when is_number(seconds), do: seconds - 20 * n
  defp remaining(_, _), do: :null

  defp trajectory_bytes do
    Path.join(System.tmp_dir!(), "orbital-anchors-*/*")
    |> Path.wildcard()
    |> Enum.sum_by(fn path ->
      case File.stat(path) do
        {:ok, stat} -> stat.size
        {:error, :enoent} -> 0
      end
    end)
  end

  defp micros(stamp), do: System.convert_time_unit(stamp, :native, :microsecond)
  defp write(j, row), do: File.write!(j.file, [:json.encode(row), "\n"], [:append])
end
