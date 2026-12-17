defmodule Orbital.MissionAnalysis.ReportStream.Directory do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.MissionAnalysis.ReportStream.Dictionary
  alias Orbital.MissionAnalysis.{Admission, OpportunityPartitions, ReportStream, WindowEvidence}

  @format "mission_report_directory.v2"
  @head "head.jsonl.gz"
  @manifest "manifest.json"

  def publish(path, raw, index, budget, publish_head) do
    store = raw["opportunities"]
    {workers, reader, ranges} = OpportunityPartitions.readers(store)
    meter = :atomics.new(1, signed: false)

    charge = fn frame ->
      total = :atomics.add_get(meter, 1, IO.iodata_length(frame))
      Admission.check!(:output_bytes, :mission, :bytes, total, budget.output_bytes, :output)
    end

    File.mkdir!(path)

    try do
      {report, _} =
        write(path, @head, charge, fn writer ->
          publish_head.(%{raw | "opportunities" => []}, writer, workers)
        end)

      shards = publish_shards(ranges, index, reader, path, charge, workers)

      head = Map.put(report["report_stream"], "file", @head)

      manifest = %{
        "format" => @format,
        "evidence_digest" => WindowEvidence.scheme(),
        "evidence_replay" => Map.get(report, "evidence_replay", :null),
        "order" => "input_asset_then_discovery",
        "head" => head,
        "shards" => shards,
        "counts" => counts(head, shards)
      }

      digest = Encoding.content_digest(manifest)
      frame = [:json.encode(Map.put(manifest, "sha256", digest)), "\n"]
      charge.(frame)
      temp = Path.join(path, @manifest <> ".partial")
      File.write!(temp, frame, [:exclusive])
      File.rename!(temp, Path.join(path, @manifest))
      total = :atomics.get(meter, 1)

      descriptor = %{
        "format" => @format,
        "counts" => manifest["counts"],
        "bytes" => total,
        "file" => @manifest,
        "sha256" => digest
      }

      {%{report | "report_stream" => descriptor}, total}
    rescue
      error ->
        File.rm_rf(path)
        reraise error, __STACKTRACE__
    end
  end

  defp publish_shards(ranges, index, reader, path, charge, workers) do
    ranges
    |> Stream.with_index()
    |> Stream.map(fn {{asset, _, _, _} = range, i} ->
      {range, i, Map.get(index, asset, %{})}
    end)
    |> Task.async_stream(
      fn {range, i, statuses} ->
        try do
          OpportunityPartitions.with_rows(reader, range, fn rows ->
            shard(path, i, elem(range, 0), rows, statuses, charge)
          end)
        rescue
          error -> {:error, error, __STACKTRACE__}
        end
      end,
      max_concurrency: workers,
      timeout: :infinity,
      ordered: true
    )
    |> Enum.map(fn
      {:ok, {:error, error, stack}} -> reraise error, stack
      {:ok, descriptor} -> descriptor
    end)
  end

  defp write(path, name, charge, fun) do
    file = Path.join(path, name)
    io = File.open!(file, [:exclusive, :write, :binary, :raw, :delayed_write])

    try do
      fun.(fn frame ->
        charge.(frame)
        :file.write(io, frame)
      end)
    catch
      kind, error ->
        stack = __STACKTRACE__
        close(io)
        :erlang.raise(kind, error, stack)
    else
      result ->
        case close(io) do
          :ok -> result
          {:error, reason} -> raise File.Error, reason: reason, action: "close", path: file
        end
    end
  end

  # A failed delayed flush can leave the descriptor open. Retry the close
  # for cleanup and preserve the first failure.
  defp close(io) do
    case :file.close(io) do
      :ok ->
        :ok

      {:error, _} = error ->
        :file.close(io)
        error
    end
  end

  defp filename(i), do: "opportunities-#{i}.jsonl.gz"

  defp shard(path, i, asset, rows, statuses, charge) do
    name = filename(i)

    write(path, name, charge, fn writer ->
      ReportStream.gzip(writer, fn sink ->
        {hash, bytes, count, dict} =
          Enum.reduce(rows, {:crypto.hash_init(:sha256), 0, 0, %Dictionary{}}, fn row,
                                                                                  {hash, bytes,
                                                                                   count, dict} ->
            {wire, dict} = Dictionary.encode(WindowEvidence.summary(row, statuses), dict)
            frame = [:json.encode(wire), "\n"]
            total = ReportStream.deliver(frame, bytes, sink, nil, :none)
            {:crypto.hash_update(hash, frame), total, count + 1, dict}
          end)

        total = ReportStream.deliver([], bytes, sink, nil, :finish)

        %{
          "asset_id" => asset,
          "file" => name,
          "sha256" => digest(hash),
          "bytes" => total,
          "opportunities" => count,
          "weight" => dict.total
        }
      end)
    end)
  end

  defp counts(head, shards) do
    Map.put(head["counts"], "opportunities", Enum.sum_by(shards, & &1["opportunities"]))
  end

  defp digest(hash), do: :crypto.hash_final(hash) |> Base.encode16(case: :lower)

  def reduce!(path, acc, fun, mode) do
    {checksum, manifest} =
      Path.join(path, @manifest) |> File.read!() |> :json.decode() |> Map.pop!("sha256")

    head = manifest["head"]
    shards = manifest["shards"]

    unless manifest["format"] == @format and
             manifest["evidence_digest"] == WindowEvidence.scheme() and
             manifest["order"] == "input_asset_then_discovery" and
             checksum == Encoding.content_digest(manifest) and
             head["file"] == @head and manifest["counts"] == counts(head, shards) and
             length(shards) == MapSet.size(MapSet.new(shards, & &1["asset_id"])),
           do: raise(ArgumentError, "invalid report manifest")

    file = checked_path(path, @head, head)
    {report, hash, counts, weight} = ReportStream.read_weighted!(file, mode)

    unless weight === head["weight"] and hash == head["sha256"] and counts == head["counts"] and
             counts["opportunities"] == 0 and
             report["evidence_digest"] == manifest["evidence_digest"] and
             Map.get(report, "evidence_replay", :null) == manifest["evidence_replay"],
           do: raise(ArgumentError, "invalid report head")

    result =
      shards
      |> Enum.with_index()
      |> Enum.reduce(acc, fn {shard, i}, acc ->
        file = checked_path(path, filename(i), shard)
        read_shard!(file, shard, acc, fun)
      end)

    {report, result}
  end

  defp checked_path(path, expected, descriptor) do
    file = Path.join(path, expected)

    unless descriptor["file"] == expected and File.lstat!(file).type == :regular and
             File.stat!(file).size == descriptor["bytes"],
           do: raise(ArgumentError, "invalid report file #{expected}")

    file
  end

  defp read_shard!(file, shard, acc, fun) do
    trailer = ReportStream.gzip_trailer!(file)
    initial = {:crypto.hash_init(:sha256), 0, 0, 0, acc, %Dictionary{}}

    {hash, crc, size, count, acc, dict} =
      file
      |> File.stream!(:line, [:compressed, :read_ahead])
      |> Enum.reduce(initial, fn line, {hash, crc, size, count, acc, dict} ->
        {row, dict} = Dictionary.decode(:json.decode(line), dict)

        unless String.ends_with?(line, "\n") and row["asset_id"] == shard["asset_id"],
          do: raise(ArgumentError, "invalid opportunity record")

        {:crypto.hash_update(hash, line), :erlang.crc32(crc, line), size + byte_size(line),
         count + 1, fun.(WindowEvidence.validate!(row), acc), dict}
      end)

    unless dict.total === shard["weight"] and count > 0 and count == shard["opportunities"] and
             digest(hash) == shard["sha256"] and
             trailer == {crc, rem(size, 0x1_0000_0000)},
           do: raise(ArgumentError, "invalid opportunity shard")

    acc
  end
end
