defmodule Orbital.MissionAnalysis.OpportunityPartitions do
  @moduledoc false
  alias Orbital.MissionAnalysis.{Admission, DiscoveryBatch, Scratch}

  alias __MODULE__.Frontier

  # A frame contains a compact routing index and one batch of nonempty pairs.
  # The directory contains one range per asset. Empty discovery batches use no disk.
  @header_bytes 32
  @peak 1
  @reserved 2
  @disk 3
  @write_us 4
  @read_us 5
  @max_offset 0x7FFF_FFFF_FFFF_FFFF
  defstruct [
    :frontier,
    :io,
    :path,
    :meter,
    :budget,
    :request_info,
    :shared?,
    :metadata_bytes,
    largest_frame: 0,
    assets: [],
    counts: %{},
    eligible_count: 0,
    eligible_bytes: 0,
    largest_index: 0,
    directory_bytes: 0,
    input_bytes: 0,
    bytes: 0
  ]

  def new_meter, do: :atomics.new(5, [])
  def reserved(meter), do: :atomics.get(meter, @reserved)

  def settle_reader(store, reader) do
    discovery_peak = :atomics.get(store.meter, @peak)
    route_peak = store.metadata_bytes + :atomics.get(reader, @peak)
    :atomics.put(store.meter, @peak, max(route_peak, discovery_peak))
    :atomics.put(store.meter, @reserved, reserved(reader))
    :atomics.add(store.meter, @read_us, :atomics.get(reader, @read_us))
    %{"discovery_peak_bytes" => discovery_peak, "route_peak_bytes" => route_peak}
  end

  def write_ms(%{meter: meter}), do: :atomics.get(meter, @write_us) / 1000

  def with_directory(nil, _, fun), do: fun.(nil)
  def with_directory(_, %{mode: :bounded}, fun), do: fun.(nil)

  def with_directory(_, _, fun) do
    Scratch.with_directory("orbital-opportunities-", fn directory, _ ->
      # The coordinator owns the writer. Concurrent readers open their own descriptors.
      File.open!(Path.join(directory, "partitions"), [:raw, :binary, :read, :write], fn io ->
        meter = new_meter()

        case fun.({io, meter, Path.join(directory, "partitions")}) do
          {:ok, report, times} ->
            {:ok, report,
             Map.merge(times, %{
               "retained_bytes" => :atomics.get(meter, @peak),
               "opportunity_spool_bytes" => :atomics.get(meter, @disk),
               "opportunity_spool_write_ms" => :atomics.get(meter, @write_us) / 1000,
               "opportunity_spool_read_ms" => :atomics.get(meter, @read_us) / 1000
             })}

          error ->
            error
        end
      end)
    end)
  end

  def new(nil, _, _, _), do: nil

  def new({io, meter, path}, budget, requests, shared) do
    info =
      if shared,
        do:
          Map.new(requests, fn r ->
            case r.subject do
              %{id: site} when is_map_key(shared.sites, site) ->
                {r.id, {site, r.duration_s}}

              _ ->
                raise ArgumentError,
                      "shared demand requires a demand entry for every request site"
            end
          end)

    metadata = if shared, do: :erlang.external_size({info, shared.sites}), else: 0

    %__MODULE__{
      io: io,
      path: path,
      meter: meter,
      request_info: info,
      budget: budget,
      shared?: not is_nil(shared),
      metadata_bytes: metadata
    }
  end

  def append(store, asset, rows, sessions) do
    pairs =
      for %{"request_id" => request, "opportunities" => [_ | _] = windows} <- rows do
        key = {asset, request}
        {windows, key, Map.fetch!(sessions, key)}
      end

    if pairs == [] do
      check(store, 0, :discovery)
      store
    else
      append_pairs(store, asset, pairs)
    end
  end

  defp append_pairs(store, asset, pairs) do
    {us, store} =
      :timer.tc(fn ->
        counts = update_counts(store.counts, pairs)
        index = routing_index(store.request_info, pairs)
        {eligible, route_size} = measure_group(store, asset, index)

        data_size = :erlang.external_size(pairs)
        index_size = :erlang.external_size(index)

        {first, previous_size, rest, directory_bytes} =
          case store.assets do
            [{^asset, first, _, prior_size} | rest] ->
              {first, prior_size, rest, store.directory_bytes}

            rest ->
              {store.bytes, 0, rest,
               store.directory_bytes +
                 :erlang.external_size({asset, @max_offset, @max_offset, @max_offset})}
          end

        group_size = previous_size + route_size + index_size
        input_bytes = store.input_bytes + data_size

        metadata =
          store.metadata_bytes + directory_bytes - store.directory_bytes +
            :erlang.external_size(counts) - :erlang.external_size(store.counts)

        store = %{store | metadata_bytes: metadata, directory_bytes: directory_bytes}

        working_bytes =
          if store.shared?, do: max(group_size, data_size + index_size), else: input_bytes

        check(store, working_bytes, :discovery)

        data = encode(pairs)
        routing = encode(index)
        header = <<byte_size(routing)::64, index_size::64, byte_size(data)::64, data_size::64>>
        stop = store.bytes + @header_bytes + byte_size(data) + byte_size(routing)
        limit = store.budget.opportunity_spool_bytes

        if stop > limit do
          Admission.check!(
            :opportunity_spool_bytes,
            :mission,
            :bytes,
            limit + 1,
            limit,
            :discovery
          )
        end

        :ok = :file.pwrite(store.io, store.bytes, [header, routing, data])
        :atomics.put(store.meter, @disk, stop)

        %{
          store
          | assets: [{asset, first, stop, group_size} | rest],
            bytes: stop,
            counts: counts,
            input_bytes: input_bytes,
            eligible_bytes: store.eligible_bytes + route_size,
            largest_frame: max(store.largest_frame, data_size),
            largest_index: max(store.largest_index, index_size),
            eligible_count: store.eligible_count + eligible
        }
      end)

    :atomics.add(store.meter, @write_us, us)
    store
  end

  defp encode(term), do: :erlang.term_to_binary(term, compressed: 1)

  defp update_counts(counts, pairs) do
    Enum.reduce(pairs, counts, fn {windows, {_, request}, _}, counts ->
      n = length(windows)
      Map.update(counts, request, n, &(&1 + n))
    end)
  end

  defp routing_index(nil, _), do: []

  defp routing_index(info, pairs) do
    for {windows, {_, request}, _} <- pairs, w <- windows do
      {_, duration} = Map.fetch!(info, request)
      start = w["starts_at_s"]
      stop = start + duration
      {request, w["id"], start, if(stop <= w["ends_at_s"], do: stop), w["ends_at_s"]}
    end
  end

  defp measure_group(store, asset, index) do
    Enum.reduce(index, {0, 0}, fn
      {_, _, _, nil, _}, acc ->
        acc

      entry, {n, bytes} ->
        {n + 1, bytes + :erlang.external_size(window(store, asset, entry))}
    end)
  end

  defp window(store, asset, {request, id, start, stop, _}) do
    {site, _} = Map.fetch!(store.request_info, request)
    %{"asset" => asset, "site" => site, "id" => id, "start_s" => start, "end_s" => stop}
  end

  defp check(store, bytes, stage) do
    demand = :atomics.get(store.meter, @reserved) + bytes

    {total, peak} =
      case Map.get(store, :frontier) do
        {:reader, _, _, _} = reader ->
          metadata = Frontier.metadata(reader, demand, store.budget.retained_bytes)
          {metadata + demand, demand}

        _ ->
          {store.metadata_bytes + demand, store.metadata_bytes + demand}
      end

    Admission.check!(:retained_bytes, :mission, :bytes, total, store.budget.retained_bytes, stage)
    if peak > :atomics.get(store.meter, @peak), do: :atomics.put(store.meter, @peak, peak)
  end

  def reserve(store, bytes) do
    check(store, bytes, :scheduling)
    :atomics.add(store.meter, @reserved, bytes)
  end

  defp frames(store, start, stop) do
    Stream.unfold(start, fn
      ^stop ->
        nil

      pos ->
        {:ok, <<index_wire::64, index_size::64, data_wire::64, data_size::64>>} =
          :file.pread(store.io, pos, @header_bytes)

        index = pos + @header_bytes
        data = index + index_wire
        {{{index, index_wire, index_size}, {data, data_wire, data_size}}, data + data_wire}
    end)
  end

  defp read(store, {offset, bytes, charge}, stage) do
    check(store, charge, stage)

    {us, value} =
      :timer.tc(fn ->
        {:ok, binary} = :file.pread(store.io, offset, bytes)
        :erlang.binary_to_term(binary)
      end)

    :atomics.add(store.meter, @read_us, us)
    value
  end

  def additive_inputs(store, scene) do
    Enum.reduce(ranges(store), {[], %{}}, fn {asset, start, stop, _}, acc ->
      Enum.reduce(frames(store, start, stop), acc, fn {index, frame}, {rows, sessions} ->
        compact =
          for {request, id, a, b, last} <- read(store, index, :scheduling),
              b != nil,
              do: %{
                "asset_id" => asset,
                "request_id" => request,
                "id" => id,
                "starts_at_s" => a,
                "ends_at_s" => last
              }

        reserve(store, 2 * :erlang.external_size(compact))
        keys = MapSet.new(compact, & &1["request_id"])

        sessions =
          if compact == [],
            do: sessions,
            else:
              Enum.reduce(read(store, frame, :scheduling), sessions, fn {_, {_, request} = key,
                                                                         packed},
                                                                        m ->
                if MapSet.member?(keys, request) do
                  reserve(store, :erlang.external_size({key, packed}))
                  Map.put(m, key, DiscoveryBatch.restore_session(packed, scene))
                else
                  m
                end
              end)

        {compact ++ rows, sessions}
      end)
    end)
  end

  def groups(store) do
    # The small joint search retains eligible windows across asset boundaries.
    if store.eligible_count <= 12 do
      check(store, store.eligible_bytes + store.largest_index, :scheduling)
    end

    Stream.map(ranges(store), &group(store, &1))
  end

  def ranges(%{frontier: {:reader, ids, _, _}}), do: Frontier.ranges(ids)
  def ranges(store), do: Enum.sort_by(store.assets, &elem(&1, 0))

  def group(store, {asset, start, stop, group_size}) do
    check(store, group_size, :scheduling)

    Enum.flat_map(frames(store, start, stop), fn {index, _} ->
      for {_, _, _, stop, _} = entry <- read(store, index, :scheduling),
          stop != nil,
          do: window(store, asset, entry)
    end)
  end

  def rows(store), do: rows(store, 0, store.bytes)

  defp rows(store, start, stop) do
    frames(store, start, stop)
    |> Stream.flat_map(fn {_, frame} ->
      Enum.flat_map(read(store, frame, :output), &elem(&1, 0))
    end)
  end

  # Reserve the largest possible set of concurrently decoded frames. A raw
  # descriptor belongs to its opener, so readers reopen only their own range.
  def readers(store) do
    bytes = store.largest_frame

    free =
      store.budget.retained_bytes - store.metadata_bytes - :atomics.get(store.meter, @reserved)

    workers = min(store.budget.workers, length(store.assets))
    count = if bytes == 0, do: 1, else: max(1, min(workers, div(free, bytes)))
    check(store, count * bytes, :output)
    reader = Map.take(store, [:path, :meter, :metadata_bytes, :budget])
    {count, reader, Enum.reverse(store.assets)}
  end

  def with_rows(reader, {_, start, stop, _}, fun) do
    File.open!(reader.path, [:read, :raw, :binary], fn io ->
      fun.(rows(Map.put(reader, :io, io), start, stop))
    end)
  end

  def load(store, chosen, scene), do: load(store, chosen, scene, {nil, 0, store.bytes, 0})

  def load(store, chosen, scene, {_, start, stop, _}) do
    {rows, sessions} =
      Enum.reduce(frames(store, start, stop), {[], %{}}, fn {index, frame}, acc ->
        if is_nil(chosen) or
             Enum.any?(
               read(store, index, :scheduling),
               fn {_, id, _, _, _} -> MapSet.member?(chosen, id) end
             ) do
          Enum.reduce(read(store, frame, :scheduling), acc, fn {rows, key, packed},
                                                               {all, sessions} ->
            selected =
              if chosen, do: Enum.filter(rows, &MapSet.member?(chosen, &1["id"])), else: rows

            if selected == [] do
              {all, sessions}
            else
              reserve(store, :erlang.external_size({selected, key, packed}))

              {[selected | all],
               Map.put(sessions, key, DiscoveryBatch.restore_session(packed, scene))}
            end
          end)
        else
          acc
        end
      end)

    {rows |> Enum.reverse() |> Enum.concat(), sessions}
  end
end
