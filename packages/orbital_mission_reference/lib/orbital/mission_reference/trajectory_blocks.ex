defmodule Orbital.MissionReference.TrajectoryBlocks do
  @moduledoc false
  alias Orbital.Astro.Trajectory.{Provider, Rows}
  alias Orbital.Astro.Propagators.J2
  alias J2.Batch
  alias Orbital.Foundation.{Epoch, Trajectory}

  @row Rows.row_bytes()

  @block_size 64
  @cache_slots 4
  # 64 blocks cover a full day at 30-second spacing and bound reconstructed
  # anchors to 4096 per reader regardless of the number of spacecraft or sites.
  @checkpoint_slots 64
  defstruct [:path, :first, :size, :replay, reconstruction: :zonal]

  def stored_anchors(count, true), do: div(count + @block_size - 1, @block_size)
  def stored_anchors(count, false), do: count

  def with_store(fun) when is_function(fun, 1), do: with_store(fn path, _ -> fun.(path) end)

  def with_store(fun) when is_function(fun, 2) do
    Orbital.MissionAnalysis.Scratch.with_directory("orbital-anchors-", fun)
  after
    for slot <- 0..(@checkpoint_slots - 1), do: Process.delete({__MODULE__, :block, slot})
    for slot <- [:bounds, :moving_cells, :path_anchors], do: Process.delete({__MODULE__, slot})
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

  # Each reader keeps the current spacecraft across site and interval lookups.
  def screen_bounds({:deferred, ref, source, build}) do
    # Moving certificates and sampled holds alternate many times per route.
    # Keep one projected spacecraft per representation on this reader.
    slot =
      case ref do
        {_, kind} when kind in [:moving_cells, :path_anchors] -> kind
        _ -> :bounds
      end

    key = {__MODULE__, slot}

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

  def propagate!(directory, scenario, step, checkpoints?, spool, prepared) do
    source = Provider.zonal!(scenario, step, prepared)
    replay = if checkpoints?, do: {scenario, step, is_binary(prepared)}
    store!(directory, scenario.id, source, spool, replay)
  end

  def store!(directory, id, %Provider{} = source, spool),
    do: store!(directory, id, source, spool, nil)

  defp store!(directory, id, %Provider{rows: rows, first: first} = source, spool, replay) do
    size = div(byte_size(rows), @row)

    {path, states} =
      if directory do
        path = Path.join(directory, Integer.to_string(System.unique_integer([:positive])))

        payload =
          if replay do
            for index <- 0..(size - 1)//@block_size,
                into: <<>>,
                do: binary_part(rows, index * @row, @row)
          else
            rows
          end

        write!(path, payload, spool)
        {path, [first, Rows.at(rows, size - 1, first)]}
      else
        {{:packed, make_ref(), rows}, Provider.states(source)}
      end

    table = %__MODULE__{
      path: path,
      first: first,
      size: size,
      replay: replay,
      reconstruction: source.reconstruction
    }

    {%Trajectory{states: states, scenario_id: id, assumptions: source.assumptions}, table}
  end

  # Public sampler/screen constructors may receive in-memory assets without their
  # prepared tables. Never interpret resampled output or a partial spool as knots.
  def with_tables(assets, tables) do
    Enum.reduce(assets, tables, fn
      %{id: id}, acc when is_map_key(acc, id) ->
        acc

      %{id: id, trajectory: %{assumptions: %{"trajectory_provider" => e}, states: states}}, acc ->
        first = hd(states)
        rows = for s <- states, into: <<>>, do: Rows.pack(s, Epoch.diff(s.epoch, first.epoch))

        unless e["reconstruction"] == "cubic_hermite_pv" and
                 e["rows_sha256"] == Orbital.Artifact.Encoding.sha256_hex(rows),
               do: raise(ArgumentError, "original provider anchors required")

        table = %__MODULE__{
          path: {:packed, make_ref(), rows},
          first: first,
          size: length(states),
          reconstruction: {:cubic, Map.fetch!(e, "acceleration_bound_km_s2")}
        }

        Map.put(acc, id, table)

      _, acc ->
        acc
    end)
  end

  defp write!(path, payload, spool) do
    if spool do
      {counter, limit} = spool

      if :atomics.add_get(counter, 1, byte_size(payload)) > limit do
        Orbital.MissionAnalysis.Admission.check!(
          :spool_bytes,
          :mission,
          :bytes,
          limit + 1,
          limit,
          :preflight
        )
      end
    end

    File.write!(path, payload, [:exclusive, :raw])
  end

  def portable(%{path: {:packed, _, _}} = table), do: table
  def portable(table), do: %{table | path: {:packed, make_ref(), File.read!(table.path)}}

  def rows(%{replay: nil} = table) do
    {:packed, _, bytes} = portable(table).path
    bytes
  end

  def rows(table) do
    for i <- 0..(stored_anchors(table.size, true) - 1), into: <<>>, do: block(table, i)
  end

  # The scheduling kernels consume absolute f64 coordinates. Keep the stored
  # propagation grid relative to the exact seed until this boundary.
  def scheduling_rows(table) do
    origin = table.first.epoch

    for <<elapsed::float-native, state::binary-size(48) <- rows(table)>>,
      into: <<>>,
      do: <<projected_time(origin, elapsed)::float-native, state::binary>>
  end

  # A locate probe needs only the first eight bytes, not a Cartesian state.
  def scheduling_time(table, index) when index >= 0 and index < table.size do
    rows = block(table, div(index, @block_size))
    offset = rem(index, @block_size) * @row
    <<_::binary-size(^offset), elapsed::float-native, _::binary>> = rows
    projected_time(table.first.epoch, elapsed)
  end

  defp projected_time(%Epoch{seconds: s, femtoseconds: 0}, t) when t == trunc(t), do: s + t
  defp projected_time(origin, t), do: Epoch.to_seconds(Epoch.add(origin, t))

  def fetch(table, index) when index >= 0 and index < table.size do
    Rows.at(block(table, div(index, @block_size)), rem(index, @block_size), table.first)
  end

  defp block(table, block) do
    id =
      case table.path do
        {:packed, ref, _} -> ref
        path -> path
      end

    key = {id, block}
    slots = if table.replay, do: @checkpoint_slots, else: @cache_slots
    cache_key = {__MODULE__, :block, rem(block, slots)}

    case Process.get(cache_key) do
      {^key, rows} ->
        rows

      _ ->
        index = block * @block_size
        count = min(table.size - index, @block_size)

        {offset, length} =
          if table.replay, do: {block * @row, @row}, else: {index * @row, count * @row}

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

        rows = restore(bytes, table.replay, index, count)
        Process.put(cache_key, {key, rows})
        rows
    end
  end

  defp restore(bytes, nil, _, _), do: bytes
  defp restore(bytes, _, _, 1), do: bytes

  defp restore(seed, {scenario, step, native?}, index, count) do
    cadence = scenario.output_step_s
    duration = min(scenario.duration_s, (index + count - 1) * cadence) - index * cadence

    case native? && Batch.available?() &&
           Batch.run(seed, scenario.central_body, duration, cadence, step) do
      {:ok, rows} when byte_size(rows) == count * @row ->
        rows

      _ ->
        first = Rows.at(seed, 0, scenario.initial_state)
        local = %{scenario | initial_state: first, duration_s: duration}
        {:ok, trajectory} = J2.propagate(local, max_step_s: step)
        ^count = length(trajectory.states)

        for state <- trajectory.states,
            into: <<>>,
            do: Rows.pack(state, Epoch.diff(state.epoch, scenario.initial_state.epoch))
    end
  end

  def states(table), do: Stream.map(0..(table.size - 1), &fetch(table, &1))
end
