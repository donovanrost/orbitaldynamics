defmodule Orbital.Conjunction.Screening.Engine do
  @moduledoc false
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Ccsds.{Cdm, ParseError}

  alias Orbital.Conjunction.Screening.{
    Assessment,
    Assumptions,
    Counts,
    Events,
    ReportSpec,
    Sort,
    Transport
  }

  def build(input, env, ctx) do
    {decoded, extra} = Sort.capture(ctx, fn acc, emit -> ingest(input, env, ctx, acc, emit) end)
    ledger = dedup(decoded, ctx)
    dataset = update_in(env.dataset, ["provenance"], &Map.merge(&1, extra))
    finish(ledger, dataset, env, ctx)
  end

  defp ingest({:ndm, chunks}, env, ctx, acc, emit) do
    sink = fn result, {i, acc} ->
      name = ordinal(i)

      identity =
        case result do
          {:ok, msg} ->
            Encoding.encode_value(%{
              msg
              | deviations: Enum.map(msg.deviations, &Map.delete(&1, :line))
            })

          {:error, _} ->
            nil
        end

      bytes = Encoding.canonical_json(identity)

      row =
        case decode(name, bytes, result, env) do
          {%{"error" => e} = m, nil} -> {Map.merge(m, rejection(name, e)), nil}
          accepted -> accepted
        end

      {i + 1, emit.(store(row, ctx), acc)}
    end

    decoder = Cdm.Collection.new({1, acc}, sink, profile: env.profile)

    {decoder, h, n} =
      Enum.reduce(chunks, {decoder, :crypto.hash_init(:sha256), 0}, fn b, {d, h, n} ->
        {Cdm.Collection.feed(d, b), :crypto.hash_update(h, b), n + byte_size(b)}
      end)

    {:ok, {_, acc}} = Cdm.Collection.finish(decoder)
    {acc, %{"ndm_sha256" => hex(h), "ndm_byte_count" => n}}
  rescue
    e in ParseError -> fail(e)
  end

  defp ingest(input, env, ctx, acc, emit) do
    unless Enumerable.impl_for(input), do: fail(:invalid_collection)

    decode = fn
      {name, b} when is_binary(name) and is_binary(b) ->
        if String.valid?(name) do
          decode(String.normalize(name, :nfc), b, Cdm.decode(b, profile: env.profile), env)
        else
          :invalid
        end

      _ ->
        :invalid
    end

    rows =
      if env.workers == 1 do
        Stream.map(input, decode)
      else
        input
        |> Stream.chunk_every(env.workers * 2)
        |> Stream.flat_map(fn batch ->
          Task.async_stream(batch, decode, max_concurrency: env.workers, timeout: :infinity)
          |> Enum.map(fn {:ok, r} -> r end)
        end)
      end

    {Enum.reduce(rows, acc, fn
       :invalid, _ -> fail(:invalid_member)
       row, a -> emit.(store(row, ctx), a)
     end), %{}}
  end

  def ordinal(i), do: Integer.to_string(i) |> String.pad_leading(20, "0")

  def rejection(name, error) do
    bytes = Encoding.canonical_json(["rejected", name, error])
    %{"byte_count" => IO.iodata_length(bytes), "sha256" => Encoding.sha256_hex(bytes)}
  end

  defp decode(name, bytes, result, env) do
    meta = %{
      "name" => name,
      "byte_count" => IO.iodata_length(bytes),
      "sha256" => Encoding.sha256_hex(bytes)
    }

    with {:ok, msg} <- result,
         {:ok, tca} <- Assessment.tai(msg.relative["TCA"]),
         {:ok, created} <- Assessment.tai(msg.header.creation_date) do
      m =
        Map.merge(meta, %{
          "originator" => msg.header.originator,
          "message_id" => msg.header.message_id,
          "deviations" => Encoding.encode_value(msg.deviations)
        })

      u =
        Assessment.build(
          name,
          msg,
          created,
          tca,
          env.selection["analysis_tai_s"],
          env.policy,
          env.eop,
          Map.get(env.assumed, name, %{})
        )

      {m, u}
    else
      {:error, e} -> {Map.merge(meta, %{"status" => "rejected", "error" => error(e)}), nil}
    end
  end

  defp error(%ParseError{} = e) do
    details = Encoding.encode_value(Map.take(e, [:line, :reason, :keyword]))

    if is_binary(e.keyword) and not String.valid?(e.keyword),
      do: details |> Map.delete("keyword") |> Map.put("keyword_hex", Base.encode16(e.keyword)),
      else: details
  end

  defp error(reason), do: %{"reason" => to_string(reason)}

  defp store({m, nil}, _), do: entry(m, nil)
  defp store({m, u}, ctx), do: entry(m, compact(u, ctx))

  def compact(u, ctx) do
    ref =
      if ctx do
        bytes = IO.iodata_to_binary(Encoding.canonical_json(u))
        {:ok, pos} = :file.position(ctx.file, :cur)
        :ok = :file.write(ctx.file, bytes)
        {pos, byte_size(bytes)}
      else
        u
      end

    {Events.compact(u, ref), Counts.diagnostics(u)}
  end

  def entry(m, payload) do
    key = if m["status"] == "rejected", do: m["name"], else: {m["originator"], m["message_id"]}
    {key, 1, m["name"], {m, payload}}
  end

  # Decisions precede the rows for each identity in the second sort. Even
  # the last digest can turn every earlier copy into a conflict.
  def dedup(decoded, ctx) do
    decisions =
      Sort.groups(
        decoded,
        &elem(&1, 0),
        fn {k, _, name, {m, _}} -> {k, 0, name, m["sha256"]} end,
        fn {_, _, _, {m, _}}, {k, 0, name, sha} ->
          {k, 0, name, if(sha == m["sha256"], do: sha)}
        end,
        &Function.identity/1
      )

    Stream.concat(decisions, decoded)
    |> Sort.sort(ctx)
    |> Stream.transform(nil, fn
      {_, 0, name, sha}, _ ->
        {[], {name, sha}}

      {_, 1, name, {m, payload}}, {first, sha} = state ->
        row =
          cond do
            m["status"] == "rejected" -> m
            is_nil(sha) -> Map.put(m, "status", "conflict")
            name == first -> Map.put(m, "status", "accepted")
            true -> Map.merge(m, %{"status" => "duplicate", "duplicate_of" => first})
          end

        {[{name, row, if(row["status"] == "accepted", do: payload)}], state}
    end)
    |> Sort.sort(ctx)
  end

  def finish(ledger, dataset, env, ctx) do
    initial = {nil, :crypto.hash_init(:sha256), 0, Counts.new(), [], 0, Transport.array_hash()}

    {last, h, n, c, sample, targets, assumptions} =
      Enum.reduce(ledger, initial, fn {name, m, payload},
                                      {prev, h, n, c, sample, targets, hash} ->
        unless valid_name?(name) and name != prev, do: fail(:invalid_collection)
        status = m["status"]
        c = %{c | "members" => Counts.inc(c["members"], status)}

        sample =
          if status in ["conflict", "rejected"] and length(sample) < 64,
            do: [member(m) | sample],
            else: sample

        {c, targets, hash} =
          case payload do
            nil ->
              {c, targets, hash}

            {{_, _, _, r}, ds} ->
              c = Counts.update(c, r.assumed, ds)

              cond do
                env.verify and r.assumed ->
                  u = Transport.read(ctx, r.ref) |> JSON.decode!()
                  {c, targets, assumption_hash(hash, u)}

                Map.has_key?(env.assumed, name) ->
                  u = if ctx, do: JSON.decode!(Transport.read(ctx, r.ref)), else: r.ref

                  unless Assumptions.target?(env.assumed[name], u),
                    do: fail(:invalid_assumed_covariance_target)

                  {c, targets + 1, hash}

                true ->
                  {c, targets, hash}
              end
          end

        {name, :crypto.hash_update(h, [m["sha256"], "  ", name, "\n"]), n + m["byte_count"], c,
         sample, targets, hash}
      end)

    if is_nil(last), do: fail(:invalid_collection)
    if targets != map_size(env.assumed), do: fail(:invalid_assumed_covariance_target)

    if env.verify and
         Transport.end_array(assumptions) != env.selection["assumed_covariance_sha256"],
       do: fail(:invalid_assumptions)

    if sample != [] and env.selection["on_member_error"] == "fail",
      do: fail({:member_errors, %{counts: c["members"], sample: Enum.reverse(sample)}})

    dataset = Map.merge(dataset, %{"sha256" => hex(h), "byte_count" => n})

    ref =
      case Dataset.from_map(dataset) do
        {:ok, descriptor} -> Dataset.ref(descriptor)
        _ -> fail(:invalid_collection)
      end

    updates =
      Stream.flat_map(ledger, fn
        {_, _, nil} -> []
        {_, _, {r, _}} -> [r]
      end)

    {events, history} =
      Events.plan(updates, env.policy["tca_tolerance_s"], env.selection["analysis_tai_s"], ctx)

    counts = Enum.reduce(events, c, &Counts.event/2)

    header = %{
      "schema_contract" => env.selection["contract"],
      "selection" => env.selection,
      "assessment_scope" => ReportSpec.assessment_scope(),
      "policy" => env.policy,
      "dataset" => dataset,
      "counts" => counts
    }

    {Transport.emit(ctx, header, ledger, events, history), ref}
  end

  defp assumption_hash(hash, u) do
    Enum.with_index(u["objects"])
    |> Enum.reduce(hash, fn {obj, i}, h ->
      if obj["covariance"]["source"] == "assumed",
        do: Transport.append(h, [u["member"], i, obj["covariance"]["evidence"]]),
        else: h
    end)
  end

  defp valid_name?(name),
    do:
      is_binary(name) and Regex.match?(~r/\A[A-Za-z0-9._\/-]+\z/, name) and
        Enum.all?(String.split(name, "/"), &(&1 not in ["", ".", ".."]))

  def member(m), do: Map.drop(m, ["sha256", "byte_count"])
  def hex(h), do: Base.encode16(:crypto.hash_final(h), case: :lower)
  def fail(reason), do: throw({:screening, reason})
end
