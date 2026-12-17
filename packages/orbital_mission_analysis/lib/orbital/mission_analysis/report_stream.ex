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

  alias __MODULE__.Directory

  @tables ~w(opportunities activities selection_decisions)
  @format "mission_report_stream.v1"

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
          Directory.publish(path, raw, index, budget, fn head, writer ->
            write(head, finalize, {:gzip, writer}, budget)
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

  defp publish(%{"format" => "mission_analysis.v1"} = raw, finalize, sink, budget) do
    {tables, metadata} = Map.split(raw, @tables)
    linked = is_map(metadata["opportunity_search"])

    if sink do
      metadata = finalize.(metadata)
      emit = fn record, state -> write_record(record, state, sink, budget) end
      initial = {:crypto.hash_init(:sha256), 0}
      state = emit.(%{"format" => @format, "linked_evidence" => linked}, initial)

      state =
        metadata
        |> Enum.sort()
        |> Enum.reduce(state, fn {key, value}, state ->
          emit_value([key], value, state, emit)
        end)

      {state, counts} =
        Enum.reduce(@tables, {state, %{}}, fn key, {state, counts} ->
          {state, n} =
            rows(key, tables[key], {state, 0}, fn row, {state, n} ->
              {emit.(%{"table" => key, "row" => row}, state), n + 1}
            end)

          {state, Map.put(counts, key, n)}
        end)

      {hash, bytes} = state
      digest = digest(hash)
      trailer = %{"sha256" => digest, "counts" => counts}
      total = deliver([:json.encode(trailer), "\n"], bytes, sink, budget, :finish)

      descriptor = %{
        "format" => @format,
        "sha256" => digest,
        "counts" => counts,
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

  # Partition nested metadata until each container fits the frame threshold.
  # Scalars and individual opportunity/decision rows are indivisible.
  defp emit_value(path, %_{} = value, state, emit) do
    emit_value(path, ReportData.encode(value), state, emit)
  end

  defp emit_value(path, value, state, emit) when is_map(value) or is_list(value) do
    if :erlang.external_size(value) > 65_536 do
      {type, children} =
        if is_map(value),
          do: {"map", Enum.sort(value)},
          else: {"list", Stream.with_index(value) |> Stream.map(fn {v, i} -> {i, v} end)}

      state = emit.(%{"path" => path, "container" => type}, state)

      Enum.reduce(children, state, fn {key, child}, s ->
        name = if type == "map", do: ReportData.field_name!(key), else: key

        if key != name and Map.has_key?(value, name),
          do: raise(ArgumentError, "duplicate report field #{name}")

        emit_value(path ++ [name], child, s, emit)
      end)
    else
      emit.(%{"path" => path, "value" => ReportData.encode(value)}, state)
    end
  end

  defp emit_value(path, value, state, emit),
    do: emit.(%{"path" => path, "value" => ReportData.encode(value)}, state)

  defp write_record(record, {hash, bytes}, sink, budget) do
    frame = [:json.encode(record), "\n"]
    total = deliver(frame, bytes, sink, budget, :none)
    {:crypto.hash_update(hash, frame), total}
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
    gzip = gzip_trailer!(path)

    state = %{
      hash: :crypto.hash_init(:sha256),
      linked: nil,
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
        record = :json.decode(line)
        state = accept(record, state)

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
        update_in(meta, path, fn items -> Enum.map(Enum.sort(items), &elem(&1, 1)) end)
      end)

    tables = Map.new(state.tables, fn {key, rows} -> {key, Enum.reverse(rows)} end)
    tables = if mode == :assemble, do: attach(tables, state.linked), else: tables

    {Map.merge(metadata, tables), digest(state.hash), state.counts}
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

  defp accept(_, %{done: true}), do: raise(ArgumentError, "record after report trailer")

  defp accept(%{"format" => @format, "linked_evidence" => linked}, %{linked: nil} = s)
       when is_boolean(linked), do: %{s | linked: linked}

  defp accept(_, %{linked: nil}), do: raise(ArgumentError, "invalid report header")

  defp accept(%{"path" => [key | _]}, %{mode: :fold} = s)
       when key not in ["evidence_digest", "evidence_replay"], do: s

  defp accept(%{"path" => [_ | _] = p, "container" => kind}, s) when kind in ["list", "map"] do
    %{
      s
      | meta: put_in(s.meta, p, %{}),
        lists: if(kind == "list", do: [p | s.lists], else: s.lists)
    }
  end

  defp accept(%{"path" => [_ | _] = p, "value" => value}, s),
    do: %{s | meta: put_in(s.meta, p, value)}

  defp accept(%{"table" => key, "row" => row}, s) when key in @tables and is_map(row) do
    if key == "opportunities" and is_map_key(s.meta, "evidence_digest") do
      unless s.meta["evidence_digest"] == WindowEvidence.scheme(),
        do: raise(ArgumentError, "unknown window evidence digest")

      WindowEvidence.validate!(row)
    end

    s = %{s | counts: Map.update!(s.counts, key, &(&1 + 1))}
    if s.mode == :fold, do: s, else: %{s | tables: Map.update!(s.tables, key, &[row | &1])}
  end

  defp accept(%{"counts" => counts, "sha256" => expected}, s) do
    unless counts == s.counts and
             expected == digest(s.hash),
           do: raise(ArgumentError, "invalid report trailer")

    %{s | done: true}
  end

  defp accept(_, _), do: raise(ArgumentError, "invalid report record")
end
