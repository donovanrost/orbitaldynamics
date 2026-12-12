defmodule Orbital.MissionReference.TrajectoryBlocks do
  @moduledoc false
  alias Orbital.Astro.Propagators.J2
  alias Orbital.Foundation.Trajectory

  @block_size 64
  @cache_slots 4
  # 64 blocks cover a full day at 30-second spacing and bound reconstructed
  # anchors to 4096 per reader regardless of the number of spacecraft or sites.
  @checkpoint_slots 64
  defstruct [:path, :blocks, :size, :replay]

  def stored_anchors(count, true), do: div(count + @block_size - 1, @block_size)
  def stored_anchors(count, false), do: count

  def with_store(fun) when is_function(fun, 1), do: with_store(fn path, _ -> fun.(path) end)

  def with_store(fun) when is_function(fun, 2) do
    path =
      Path.join(
        System.tmp_dir!(),
        "orbital-anchors-" <> Base.url_encode64(:crypto.strong_rand_bytes(18))
      )

    caller = self()

    {keeper, monitor} =
      spawn_monitor(fn ->
        watched = Process.monitor(caller)
        File.mkdir!(path)
        {:ok, supervisor} = Task.Supervisor.start_link()
        send(caller, {self(), :ready, supervisor})

        receive do
          {:DOWN, ^watched, :process, ^caller, _} -> :ok
          {^caller, :release} -> :ok
        end

        Supervisor.stop(supervisor)
        File.rm_rf!(path)
      end)

    supervisor =
      receive do
        {^keeper, :ready, supervisor} -> supervisor
        {:DOWN, ^monitor, :process, ^keeper, reason} -> exit(reason)
      end

    try do
      fun.(path, supervisor)
    catch
      kind, error ->
        stack = __STACKTRACE__
        release(caller, keeper, monitor)
        :erlang.raise(kind, error, stack)
    else
      result ->
        case release(caller, keeper, monitor) do
          :normal -> result
          reason -> exit(reason)
        end
    after
      for slot <- 0..(@checkpoint_slots - 1), do: Process.delete({__MODULE__, :block, slot})
      Process.delete({__MODULE__, :bounds})
    end
  end

  # Each synchronous slot gets a fresh heap. The store keeper stops its
  # supervisor before removing files if the requesting process disappears.
  def prepare!(supervisor, fun) do
    supervisor
    |> Task.Supervisor.async_nolink(fn -> guarded(fun) end, shutdown: :brutal_kill)
    |> await_prepared!()
  end

  def prepare!(fun), do: Task.async(fn -> guarded(fun) end) |> await_prepared!()

  defp guarded(fun) do
    {:ok, fun.()}
  catch
    kind, reason -> {:error, kind, reason, __STACKTRACE__}
  end

  defp await_prepared!(task) do
    case Task.await(task, :infinity) do
      {:ok, result} -> result
      {:error, kind, reason, stack} -> :erlang.raise(kind, reason, stack)
    end
  end

  defp release(caller, keeper, monitor) do
    send(keeper, {caller, :release})

    receive do
      {:DOWN, ^monitor, :process, ^keeper, reason} -> reason
    end
  end

  # Each reader keeps the current spacecraft across site and interval lookups.
  def screen_bounds({:deferred, ref, source, build}) do
    key = {__MODULE__, :bounds}

    case Process.get(key) do
      {^ref, value} ->
        value

      _ ->
        value = build.(source)
        Process.put(key, {ref, value})
        value
    end
  end

  def screen_bounds(value), do: value

  def propagate!(directory, scenario, step, checkpoints? \\ false, spool \\ nil) do
    replay = if checkpoints?, do: {scenario, step}
    path = Path.join(directory, Integer.to_string(System.unique_integer([:positive])))

    {:ok, {table, endpoints}, assumptions} =
      J2.propagate_into(scenario, [max_step_s: step], fn states ->
        File.open!(path, [:write, :binary, :exclusive], fn file ->
          {blocks, _, count, first, last} =
            states
            |> Stream.chunk_every(@block_size)
            |> Enum.reduce({[], 0, 0, nil, nil}, fn batch, {blocks, offset, count, first, _} ->
              payload =
                if checkpoints? do
                  # Store a seed and length. The last batch can end on a shortened cadence.
                  {hd(batch), length(batch), count}
                else
                  List.to_tuple(batch)
                end

              bytes = :erlang.term_to_binary(payload)
              len = byte_size(bytes)

              if spool do
                {counter, limit} = spool
                required = :atomics.add_get(counter, 1, len)
                # Report the first unreservable byte. Concurrent blocks can
                # arrive in any order; this mission-wide offset is invariant.
                if required > limit,
                  do:
                    Orbital.MissionAnalysis.Admission.check!(
                      :spool_bytes,
                      :mission,
                      :bytes,
                      limit + 1,
                      limit,
                      :preflight
                    )
              end

              :ok = IO.binwrite(file, bytes)

              {[{offset, len} | blocks], offset + len, count + length(batch), first || hd(batch),
               List.last(batch)}
            end)

          {%__MODULE__{
             path: path,
             size: count,
             replay: replay,
             blocks: List.to_tuple(Enum.reverse(blocks))
           }, [first, last]}
        end)
      end)

    {%Trajectory{states: endpoints, scenario_id: scenario.id, assumptions: assumptions}, table}
  end

  def portable(table), do: %{table | path: {:packed, make_ref(), File.read!(table.path)}}

  def fetch(table, index) do
    block = div(index, @block_size)

    id =
      case table.path do
        {:packed, ref, _} -> ref
        path -> path
      end

    key = {id, block}
    slots = if table.replay, do: @checkpoint_slots, else: @cache_slots
    cache_key = {__MODULE__, :block, rem(block, slots)}

    states =
      case Process.get(cache_key) do
        {^key, states} ->
          states

        _ ->
          {offset, length} = elem(table.blocks, block)

          bytes =
            case table.path do
              {:packed, _, data} ->
                binary_part(data, offset, length)

              path ->
                File.open!(path, [:read, :raw, :binary], fn file ->
                  {:ok, bytes} = :file.pread(file, offset, length)
                  bytes
                end)
            end

          states = restore(:erlang.binary_to_term(bytes, [:safe]), table.replay)

          Process.put(cache_key, {key, states})
          states
      end

    elem(states, rem(index, @block_size))
  end

  defp restore(states, nil), do: states
  defp restore({first, 1, _}, _), do: {first}

  defp restore({first, count, start_index}, {scenario, step}) do
    offset = start_index * scenario.output_step_s
    stop = min(scenario.duration_s, (start_index + count - 1) * scenario.output_step_s)
    local = %{scenario | initial_state: first, duration_s: stop - offset}
    {:ok, trajectory} = J2.propagate(local, max_step_s: step)
    ^count = length(trajectory.states)
    List.to_tuple(trajectory.states)
  end

  def states(table), do: Stream.map(0..(table.size - 1), &fetch(table, &1))
end
