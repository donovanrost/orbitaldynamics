defmodule Orbital.MissionAnalysis.ReportStream do
  @moduledoc """
  Ordered publication of final mission reports. A report sink accepts JSON Lines
  iodata and acknowledges each write with `:ok`. Use `{:gzip, writer}` for a
  gzip file with an exact compressed-byte budget. The last record checksums
  the preceding bytes and records table lengths. `read!/1` collects a published
  stream and resolves decision and activity evidence by opportunity ID.

  For admitted shared demand, `{:directory, new_path}` writes one gzip
  shard per nonempty spacecraft and publishes `manifest.json` last. Use
  `reduce_opportunities!/3` to verify and fold without assembling the report.
  Only proposed or booked windows carry inline evidence. Other decisions
  link to a digest for on-demand replay.
  """
  alias Orbital.MissionAnalysis.{
    Admission,
    OpportunityPartitions,
    ReportData,
    Scheduling.SharedDemand,
    WindowEvidence
  }

  alias __MODULE__.{Blocks, Dictionary, Directory, InputDigest}

  @tables ~w(opportunities activities selection_decisions)
  @format "mission_report_stream.v2"

  @doc false
  def validate_options!(opts) do
    sink = opts[:report_sink]

    if match?({:directory, _}, sink) and
         not (is_map(opts[:shared_demand]) and is_struct(opts[:admission], Admission)),
       do: raise(ArgumentError, "directory publication requires admitted shared demand")

    unless match?({:directory, path} when is_binary(path) and path != "", sink) or is_nil(sink) or
             is_function(sink, 1) or
             match?({:gzip, writer} when is_function(writer, 1), sink),
           do: raise(ArgumentError, "report_sink requires a writer or {:gzip, writer}")

    if sink && match?(%{mode: :bounded}, opts[:shared_demand]),
      do: raise(ArgumentError, "report_sink requires a full mission analysis report")

    :ok
  end

  def finish(%{"format" => "mission_analysis.v1"} = raw, finalize, sink, budget) do
    search = raw["scheduling_search"]
    compact = search["strategy"] == "shared_site_demand" and is_map(raw["opportunity_search"])

    if compact do
      decisions =
        Enum.reject(raw["selection_decisions"], &(&1["reason"] == "outside_shared_demand_route"))

      index =
        WindowEvidence.dispositions(
          decisions,
          raw["activities"],
          search["ledger_feedback"] == true
        )

      raw =
        raw
        |> Map.put("selection_decisions", decisions)
        |> Map.put("evidence_digest", WindowEvidence.scheme())

      case sink do
        {:directory, path} ->
          Directory.publish(path, raw, index, budget, fn head, writer, workers ->
            gzip(writer, &publish(head, finalize, &1, budget, workers))
          end)

        _ ->
          rows =
            case raw["opportunities"] do
              %OpportunityPartitions{} = store -> OpportunityPartitions.rows(store)
              rows -> rows
            end

          summaries =
            Stream.map(rows, &WindowEvidence.summary(&1, Map.get(index, &1["asset_id"], %{})))

          write(%{raw | "opportunities" => summaries}, finalize, sink, budget)
      end
    else
      write(raw, finalize, sink, budget)
    end
  end

  def finish(report, finalize, nil, _budget), do: {finalize.(report), nil}

  def finish(_, _, _, _),
    do: raise(ArgumentError, "report_sink requires a mission analysis report")

  defp write(raw, finalize, {:gzip, writer}, budget) do
    gzip(writer, &publish(raw, finalize, &1, budget))
  end

  defp write(raw, finalize, sink, budget), do: publish(raw, finalize, sink, budget)

  @doc false
  def gzip(writer, fun) do
    stream = :zlib.open()

    try do
      :ok = :zlib.deflateInit(stream, 1, :deflated, 31, 8, :default)
      fun.({writer, stream})
    after
      :zlib.close(stream)
    end
  end

  defp publish(%{"format" => "mission_analysis.v1"} = raw, finalize, sink, budget, workers \\ nil) do
    {tables, metadata} = Map.split(raw, @tables)
    linked = is_map(metadata["opportunity_search"])

    if sink do
      metadata = finalize.(metadata)

      {head, blocks, block_counts} =
        if workers do
          Blocks.split(Map.merge(metadata, tables))
        else
          {Map.merge(metadata, tables), [], %{}}
        end

      {inline, fields} = Map.split(head, @tables)
      emit = fn record, state -> write_record(record, state, sink, budget) end
      initial = {:crypto.hash_init(:sha256), 0, %Dictionary{}}

      state =
        emit.(
          %{
            "format" => @format,
            "linked_evidence" => linked,
            "policy_sha256" => policy_digest(metadata)
          },
          initial
        )

      state =
        fields
        |> Enum.sort()
        |> Enum.reduce(state, fn {key, value}, state ->
          emit_value([key], value, state, emit)
        end)

      {state, counts} =
        Enum.reduce(@tables, {state, %{}}, fn key, {state, counts} ->
          {state, n} =
            rows(key, inline[key], {state, 0}, fn row, {state, n} ->
              {emit.(%{"table" => key, "row" => row}, state), n + 1}
            end)

          {state, Map.put(counts, key, n)}
        end)

      {state, counts} =
        if workers do
          counts =
            Enum.reduce(~w(activities selection_decisions), counts, fn key, acc ->
              Map.put(acc, key, Map.get(block_counts, key, 0))
            end)

          state =
            blocks
            |> Blocks.encode(workers)
            |> Enum.reduce(state, fn {frame, weight}, {hash, bytes, dict} ->
              total = deliver(frame, bytes, sink, budget, :none)
              {:crypto.hash_update(hash, frame), total, %{dict | total: dict.total + weight}}
            end)

          {state, counts}
        else
          {state, counts}
        end

      {hash, bytes, dict} = state
      digest = digest(hash)

      trailer = %{
        "sha256" => digest,
        "counts" => counts,
        "weight" => dict.total,
        "block_counts" => block_counts
      }

      total = deliver([:json.encode(trailer), "\n"], bytes, sink, budget, :finish)

      descriptor = %{
        "format" => @format,
        "sha256" => digest,
        "counts" => counts,
        "weight" => dict.total,
        "bytes" => total
      }

      report =
        metadata
        |> Map.take(
          ~w(execution_boundary time_system sparse_discovery evidence_digest evidence_replay)
        )
        |> Map.put("format", "mission_analysis_manifest.v1")
        |> Map.put("analyses", [])
        |> Map.put(
          "requests",
          Enum.map(
            metadata["requests"] || [],
            &Map.take(&1, ~w(request_id opportunity_count status reasons))
          )
        )
        |> Map.put(
          "activities",
          Enum.map(
            tables["activities"],
            &Map.take(&1, ~w(id request_id asset_id starts_at_s ends_at_s))
          )
        )
        |> Map.put("report_stream", descriptor)

      {report, total}
    else
      tables =
        Map.new(@tables, fn key ->
          {key, rows(key, tables[key], [], &[&1 | &2]) |> Enum.reverse()}
        end)

      {finalize.(Map.merge(ReportData.encode(metadata), attach(tables, linked))), nil}
    end
  end

  defp rows("opportunities", values, acc, fun) do
    Enum.reduce(values, acc, fn
      %{"evidence_sha256" => _} = summary, acc -> fun.(summary, acc)
      row, acc -> fun.(ReportData.encode(row), acc)
    end)
  end

  defp rows(_, values, acc, fun), do: Enum.reduce(values, acc, &fun.(ReportData.encode(&1), &2))

  defp attach(tables, false), do: tables

  defp attach(tables, true) do
    opportunities = tables["opportunities"]
    evidence = Map.new(opportunities, &{&1["id"], WindowEvidence.resolve(&1)})

    skips =
      for row <- opportunities,
          row["disposition"] == "outside_route",
          do: SharedDemand.skipped_decision(row)

    tables = Map.update!(tables, "selection_decisions", &(&1 ++ skips))

    Enum.reduce(~w(activities selection_decisions), tables, fn key, tables ->
      Map.update!(tables, key, fn rows ->
        Enum.map(rows, fn row ->
          Map.put(row, "opportunity_evidence", Map.get(evidence, row["opportunity_id"]) || :null)
        end)
      end)
    end)
  end

  @chunk 131_072

  # Split large branches recursively. Keep consecutive siblings together so
  # paths are paid once per chunk and repeated maps stay visible to the codec.
  defp emit_value(path, %_{} = value, state, emit),
    do: emit_value(path, ReportData.encode(value), state, emit)

  defp emit_value(path, value, state, emit) do
    if (is_map(value) or is_list(value)) and :erlang.external_size(value) > @chunk do
      {kind, entries} =
        if is_map(value) do
          {"map", Enum.sort(value)}
        else
          {"list", Stream.with_index(value, fn v, i -> {i, v} end)}
        end

      state = emit.(%{"path" => path, "container" => kind}, state)

      {state, pending, _} =
        Enum.reduce(entries, {state, [], 0}, fn {key, child}, {state, pending, size} ->
          name = if kind == "map", do: ReportData.field_name!(key), else: key

          if key != name and Map.has_key?(value, name),
            do: raise(ArgumentError, "duplicate report field #{name}")

          n = :erlang.external_size(child) + :erlang.external_size(name)

          cond do
            n > @chunk ->
              state = flush(path, pending, state, emit)
              {emit_value(path ++ [name], child, state, emit), [], 0}

            size + n > @chunk ->
              {flush(path, pending, state, emit), [{name, child}], n}

            true ->
              {state, [{name, child} | pending], size + n}
          end
        end)

      flush(path, pending, state, emit)
    else
      emit.(%{"path" => path, "value" => ReportData.encode(value)}, state)
    end
  end

  defp flush(_, [], state, _), do: state

  defp flush(path, [{i, _} | _] = entries, state, emit) when is_integer(i) do
    values = Enum.reverse(entries) |> Enum.map(&elem(&1, 1))

    emit.(
      %{"path" => path, "offset" => i + 1 - length(values), "value" => ReportData.encode(values)},
      state
    )
  end

  defp flush(path, entries, state, emit) do
    emit.(
      %{"path" => path, "chunk" => true, "value" => ReportData.encode(Map.new(entries))},
      state
    )
  end

  defp transform(%{"value" => v} = record, dict, fun) do
    {v, dict} = fun.(v, dict)
    {%{record | "value" => v}, dict}
  end

  defp transform(%{"row" => v} = record, dict, fun) do
    {v, dict} = fun.(v, dict)
    {%{record | "row" => v}, dict}
  end

  defp transform(record, dict, _), do: {record, dict}

  defp write_record(record, {hash, bytes, dict}, sink, budget) do
    {record, dict} = transform(record, dict, &Dictionary.encode/2)
    frame = [:json.encode(record), "\n"]
    total = deliver(frame, bytes, sink, budget, :none)
    {:crypto.hash_update(hash, frame), total, dict}
  end

  @doc false
  def deliver(frame, bytes, {sink, stream}, budget, flush) do
    compressed = :zlib.deflate(stream, frame, flush)
    total = deliver(compressed, bytes, sink, budget, flush)
    if flush == :finish, do: :ok = :zlib.deflateEnd(stream)
    total
  end

  def deliver([], bytes, sink, _budget, _) when is_function(sink, 1), do: bytes

  def deliver(frame, bytes, sink, budget, _flush) when is_function(sink, 1) do
    total = bytes + IO.iodata_length(frame)

    if budget,
      do: Admission.check!(:output_bytes, :mission, :bytes, total, budget.output_bytes, :output)

    case sink.(frame) do
      :ok -> total
      error -> raise ArgumentError, "final report write failed: #{inspect(error)}"
    end
  end

  defp digest(hash), do: hash |> :crypto.hash_final() |> Base.encode16(case: :lower)

  @doc "Validate a complete report stream and reconstruct the assembled report."
  def read!(path) do
    if File.dir?(path) do
      {head, rows} = Directory.reduce!(path, [], &[&1 | &2], :head)
      {tables, metadata} = Map.split(head, @tables)
      Map.merge(metadata, attach(Map.put(tables, "opportunities", Enum.reverse(rows)), true))
    else
      {report, _, _} = read_file!(path)
      report
    end
  end

  @doc """
  Fold a published directory's opportunities in discovery order. The
  accumulator is returned only after all files validate. A callback can
  see a prefix of a corrupt shard, so defer side effects until success.
  Metadata and decision tables are checked without retaining them.
  """
  def reduce_opportunities!(path, acc, fun) do
    {_, result} = Directory.reduce!(path, acc, fun, :fold)
    result
  end

  @doc false
  def read_file!(path, mode \\ :assemble) do
    {report, hash, counts, _} = read_weighted!(path, mode)
    {report, hash, counts}
  end

  @doc false
  def read_weighted!(path, mode) do
    gzip = gzip_trailer!(path)

    state = %{
      hash: :crypto.hash_init(:sha256),
      linked: nil,
      dict: %Dictionary{},
      policy: nil,
      blocks: %{},
      block_counts: %{},
      mode: mode,
      counts: Map.new(@tables, &{&1, 0}),
      meta: %{},
      lists: [],
      tables: Map.new(@tables, &{&1, []}),
      done: false,
      crc: 0,
      bytes: 0
    }

    state =
      path
      |> File.stream!(:line, [:compressed, :read_ahead])
      |> Enum.reduce(state, fn line, state ->
        unless String.ends_with?(line, "\n"), do: raise(ArgumentError, "truncated report record")
        {record, dict} = transform(:json.decode(line), state.dict, &Dictionary.decode/2)
        state = accept(record, %{state | dict: dict})

        state =
          if gzip,
            do: %{
              state
              | crc: :erlang.crc32(state.crc, line),
                bytes: state.bytes + byte_size(line)
            },
            else: state

        if state.done, do: state, else: %{state | hash: :crypto.hash_update(state.hash, line)}
      end)

    unless state.done, do: raise(ArgumentError, "missing report trailer")

    if gzip && gzip != {state.crc, rem(state.bytes, 0x1_0000_0000)},
      do: raise(ArgumentError, "invalid gzip report trailer")

    metadata =
      Enum.reduce(state.lists, state.meta, fn path, meta ->
        update_in(meta, path, fn items ->
          for i <- 0..(map_size(items) - 1)//1 do
            case Map.fetch(items, i) do
              {:ok, v} -> v
              :error -> raise ArgumentError, "missing report list index"
            end
          end
        end)
      end)

    tables = Map.new(state.tables, fn {key, rows} -> {key, Enum.reverse(rows)} end)

    {tables, metadata} =
      Map.merge(metadata, tables) |> Blocks.restore(state.blocks) |> Map.split(@tables)

    tables = if mode == :assemble, do: attach(tables, state.linked), else: tables

    if mode != :fold, do: verify_inputs!(metadata, state.policy)
    {Map.merge(metadata, tables), digest(state.hash), state.counts, state.dict.total}
  end

  defp field(value, []), do: value
  defp field(map, [key | path]) when is_map(map), do: field(map[key], path)
  defp field(_, _), do: nil

  defp policies(metadata) do
    [
      field(metadata, ~w(assumptions attitude path_constraints)),
      field(metadata, ~w(attitude_planning path_constraints policy))
    ]
    |> Enum.filter(&is_map/1)
  end

  defp policy_digest(metadata) do
    case policies(metadata) do
      [] -> :null
      [policy | _] -> InputDigest.policy(policy)
    end
  end

  defp verify_inputs!(metadata, digest) do
    if expected = field(metadata, ~w(evidence_replay study_sha256)) do
      unless InputDigest.study(metadata["attitude_study_configuration"]) == expected,
        do: raise(ArgumentError, "invalid report study digest")
    end

    policies = policies(metadata)

    unless (policies == [] and digest == :null) or
             (policies != [] and Enum.all?(policies, &(InputDigest.policy(&1) == digest))),
           do: raise(ArgumentError, "invalid report policy digest")
  end

  # OTP's transparent gzip file reader accepts a truncated gzip footer even
  # when every JSON record has been read. Verify the member trailer as well.
  @doc false
  def gzip_trailer!(path) do
    File.open!(path, [:read, :raw, :binary], fn io ->
      if :file.pread(io, 0, 2) == {:ok, <<31, 139>>} do
        {:ok, size} = :file.position(io, :eof)

        case :file.pread(io, max(0, size - 8), 8) do
          {:ok, <<crc::little-32, count::little-32>>} -> {crc, count}
          _ -> raise ArgumentError, "missing report trailer"
        end
      end
    end)
  end

  defp merge_new!(map, items) do
    Map.merge(map, items, fn _, _, _ -> raise ArgumentError, "duplicate report field" end)
  end

  defp put_new!(map, path, value) do
    update_in(map, path, fn
      nil -> value
      _ -> raise ArgumentError, "duplicate report field"
    end)
  end

  defp accept(_, %{done: true}), do: raise(ArgumentError, "record after report trailer")

  defp accept(
         %{"format" => @format, "linked_evidence" => linked, "policy_sha256" => policy},
         %{linked: nil} = s
       )
       when is_boolean(linked), do: %{s | linked: linked, policy: policy}

  defp accept(_, %{linked: nil}), do: raise(ArgumentError, "invalid report header")

  defp accept(%{"block" => wire}, s), do: Blocks.accept(wire, s)

  defp accept(%{"path" => [key | _]}, %{mode: :fold} = s)
       when key not in ["evidence_digest", "evidence_replay"], do: s

  defp accept(%{"path" => [_ | _] = p, "container" => kind}, s) when kind in ["list", "map"] do
    %{
      s
      | meta: put_new!(s.meta, p, %{}),
        lists: if(kind == "list", do: [p | s.lists], else: s.lists)
    }
  end

  defp accept(%{"path" => [_ | _] = p, "offset" => start, "value" => items}, s)
       when is_integer(start) and start >= 0 and is_list(items) do
    %{
      s
      | meta:
          update_in(
            s.meta,
            p,
            &merge_new!(&1, Map.new(Enum.with_index(items, fn v, i -> {i + start, v} end)))
          )
    }
  end

  defp accept(%{"path" => [_ | _] = p, "chunk" => true, "value" => items}, s) when is_map(items),
    do: %{s | meta: update_in(s.meta, p, &merge_new!(&1, items))}

  defp accept(%{"offset" => _}, _), do: raise(ArgumentError, "invalid report list chunk")
  defp accept(%{"chunk" => _}, _), do: raise(ArgumentError, "invalid report map chunk")

  defp accept(%{"path" => [_ | _] = p, "value" => value}, s),
    do: %{s | meta: put_new!(s.meta, p, value)}

  defp accept(%{"table" => key, "row" => row}, s) when key in @tables and is_map(row) do
    if key == "opportunities" and is_map_key(s.meta, "evidence_digest") do
      unless s.meta["evidence_digest"] == WindowEvidence.scheme(),
        do: raise(ArgumentError, "unknown window evidence digest")

      WindowEvidence.validate!(row)
    end

    s = %{s | counts: Map.update!(s.counts, key, &(&1 + 1))}

    case s.mode do
      :fold ->
        s

      {:head, visit} when key == "opportunities" ->
        visit.(row)
        s

      _ ->
        %{s | tables: Map.update!(s.tables, key, &[row | &1])}
    end
  end

  defp accept(
         %{
           "counts" => counts,
           "sha256" => expected,
           "weight" => weight,
           "block_counts" => blocks
         },
         s
       ) do
    unless blocks === s.block_counts and weight === s.dict.total and counts === s.counts and
             expected == digest(s.hash),
           do: raise(ArgumentError, "invalid report trailer")

    %{s | done: true}
  end

  defp accept(_, _), do: raise(ArgumentError, "invalid report record")
end
