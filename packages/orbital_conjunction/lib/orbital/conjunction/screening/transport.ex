defmodule Orbital.Conjunction.Screening.Transport do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.Conjunction.Screening.{Engine, Pool, ReportSpec}
  @sections ~w(ledger events updates)
  @transport "framed_ndjson.v1"

  def workspace(parent, opts, fun), do: Pool.with_heap(fn -> scratch(parent, opts, fun) end)

  defp scratch(parent, opts, fun) do
    dir = unique(opts[:work_dir] || parent)
    File.mkdir!(dir)

    try do
      File.chmod!(dir, 0o700)

      File.open!(
        Path.join(dir, "payload"),
        [:read, :write, :raw, :binary, :delayed_write],
        fn file ->
          fun.(%{
            dir: dir,
            file: file,
            offset: :counters.new(1, []),
            budget: opts[:sort_bytes] || 524_288
          })
        end
      )
    after
      File.rm_rf!(dir)
    end
  end

  def publish(path, opts, fun) do
    parent = Path.dirname(path)
    stage = unique(parent)
    if File.exists?(path), do: Engine.fail(:destination_exists)
    File.mkdir!(stage)

    try do
      result = workspace(parent, opts, fn ctx -> fun.(Map.put(ctx, :output, stage)) end)
      if match?({:ok, _}, result), do: File.rename!(stage, path)
      result
    after
      File.rm_rf!(stage)
    end
  end

  defp unique(parent),
    do: Path.join(parent, ".screening-" <> Base.url_encode64(:crypto.strong_rand_bytes(16)))

  def read(ctx, {pos, size}) do
    {:ok, data} = :file.pread(ctx.file, pos, size)
    data
  end

  def emit(nil, h, ledger, events, history) do
    grouped = Enum.group_by(history, &elem(&1, 0), fn {_, _, r} -> r.ref end)

    events =
      Enum.map(events, fn {e, _} -> Map.put(e, "updates", Map.fetch!(grouped, e["event_id"])) end)

    report =
      h
      |> put_in(["dataset", "members"], Enum.map(ledger, fn {_, m, _} -> manifest(m) end))
      |> Map.put("members", Enum.map(ledger, fn {_, m, _} -> Engine.member(m) end))
      |> Map.put("events", events)

    Map.put(report, "report_sha256", ReportSpec.digest(report))
  end

  def emit(ctx, h, ledger, events, history) do
    {prefix, suffix} = Map.split(h["dataset"], ["byte_count", "kind"])

    hash =
      init()
      |> push([
        "{",
        fields(Map.take(h, ["assessment_scope", "counts"])),
        ",\"dataset\":{",
        fields(prefix),
        ",\"members\":["
      ])

    {hash, ledger_info} =
      writer(ctx, "ledger", fn w ->
        Enum.reduce(ledger, {hash, w}, fn {_, m, _}, {hash, w} ->
          {push(hash, [comma(w), json(manifest(m))]), write(w, json(m))}
        end)
      end)

    hash = push(hash, ["],", fields(suffix), "},\"events\":["])
    # Expand each sorted summary to one opener and count-1 separators
    # lazily, so even a single long history only needs one row in hand.
    openers =
      Stream.flat_map(events, fn {e, _} ->
        Stream.map(1..e["update_count"], fn i -> if i == 1, do: e end)
      end)

    ordered = Stream.zip(openers, history)

    {{hash, update_info}, event_info} =
      writer(ctx, "events", fn ew ->
        {{hash, ew}, uw} =
          writer(ctx, "updates", fn uw ->
            {hash, ew, uw} =
              Enum.reduce(ordered, {hash, ew, uw}, fn {event, {_, _, r}}, {hash, ew, uw} ->
                {hash, ew} =
                  if event do
                    bytes = json(event)
                    prefix = if ew.rows == 0, do: "", else: "]},"

                    {push(hash, [
                       prefix,
                       binary_part(bytes, 0, byte_size(bytes) - 1),
                       ",\"updates\":["
                     ]), write(ew, bytes)}
                  else
                    {push(hash, ","), ew}
                  end

                bytes = read(ctx, r.ref)
                {push(hash, bytes), ew, write(uw, bytes)}
              end)

            {{hash, ew}, uw}
          end)

        {{hash, uw}, ew}
      end)

    hash = push(hash, [if(event_info["row_count"] > 0, do: "]}", else: ""), "],\"members\":["])

    {hash, _} =
      Enum.reduce(ledger, {hash, ""}, fn {_, m, _}, {hash, sep} ->
        {push(hash, [sep, json(Engine.member(m))]), ","}
      end)

    digest =
      hash
      |> push(["],", fields(Map.take(h, ["policy", "schema_contract", "selection"])), "}"])
      |> Engine.hex()

    meta =
      Map.merge(h, %{
        "transport" => @transport,
        "report_sha256" => digest,
        "streams" => %{"events" => event_info, "updates" => update_info, "ledger" => ledger_info}
      })

    if ctx.output, do: File.write!(Path.join(ctx.output, "metadata.json"), [json(meta), "\n"])
    meta
  end

  # Verification emits the same canonical byte stream into the hashes only.
  defp writer(%{output: nil}, _, fun), do: write_stream(nil, fun)

  defp writer(ctx, name, fun) do
    File.open!(
      Path.join(ctx.output, name <> ".ndjson"),
      [:write, :raw, :binary, :delayed_write],
      &write_stream(&1, fun)
    )
  end

  defp write_stream(file, fun) do
    {result, w} = fun.(%{file: file, rows: 0, size: 0, h: init()})
    {result, descriptor(w)}
  end

  defp descriptor(w),
    do: %{"row_count" => w.rows, "byte_count" => w.size, "sha256" => Engine.hex(w.h)}

  defp comma(%{rows: 0}), do: ""
  defp comma(_), do: ","

  defp write(w, b) do
    if w.file, do: :ok = :file.write(w.file, [b, "\n"])
    %{w | rows: w.rows + 1, size: w.size + byte_size(b) + 1, h: push(w.h, [b, "\n"])}
  end

  defp manifest(m), do: Map.take(m, ~w(name sha256 byte_count))

  defp fields(map),
    do:
      map
      |> Enum.sort()
      |> Enum.map(fn {k, v} -> [json(k), ":", json(v)] end)
      |> Enum.intersperse(",")

  defp json(v), do: IO.iodata_to_binary(Encoding.canonical_json(v))
  defp init, do: :crypto.hash_init(:sha256)
  defp push(h, b), do: :crypto.hash_update(h, b)
  def array_hash, do: {push(init(), "["), ""}
  def append({h, sep}, row), do: {push(h, [sep, json(row)]), ","}
  def end_array({h, _}), do: Engine.hex(push(h, "]"))

  def metadata(path), do: Path.join(path, "metadata.json") |> File.read!() |> parse()

  def rows(path, name) when name in @sections do
    Path.join(path, name <> ".ndjson")
    |> File.stream!(:line, [:raw, :read_ahead])
    |> Stream.map(&parse/1)
  end

  defp parse(line) do
    row = JSON.decode!(line)

    unless is_map(row) and json(row) <> "\n" == line,
      do: raise(ArgumentError, "invalid screening row")

    row
  end

  def materialize(path) do
    h = metadata(path) |> Map.drop(["transport", "streams"])
    ledger = Enum.to_list(rows(path, "ledger"))

    {events, []} =
      Enum.map_reduce(rows(path, "events"), Enum.to_list(rows(path, "updates")), fn e, us ->
        {group, rest} = Enum.split(us, e["update_count"])
        {Map.put(e, "updates", group), rest}
      end)

    h
    |> put_in(["dataset", "members"], Enum.map(ledger, &manifest/1))
    |> Map.put("members", Enum.map(ledger, &Engine.member/1))
    |> Map.put("events", events)
  end
end
