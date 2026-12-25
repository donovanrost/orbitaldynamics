defmodule Orbital.Conjunction.Screening.Engine do
  @moduledoc false
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Ccsds.{Cdm, ParseError}

  alias Orbital.Conjunction.Screening.{
    Assessment,
    Assumptions,
    Counts,
    Events,
    Pool,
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

  defp ingest(input, env, ctx, acc, emit) do
    config = %{
      profile: env.profile,
      policy: env.policy,
      analysis: env.selection["analysis_tai_s"],
      assumed: env.assumed,
      eop: env.eop
    }

    work =
      case input do
        {:ndm, _} -> &ndm_member(&1, config)
        _ -> &named_member(&1, config)
      end

    framed = not is_nil(ctx)

    Pool.run(
      env.workers,
      fn item ->
        {member, update} = work.(item)
        {member, if(update, do: prepare(update, framed))}
      end,
      acc,
      fn row, a -> emit.(store(row, ctx), a) end,
      &produce(input, env.profile, &1, &2)
    )
  end

  defp produce({:ndm, chunks}, profile, acc, emit) do
    sink = fn result, {i, a} -> {i + 1, emit.({ordinal(i), result}, a)} end
    decoder = Cdm.Collection.new({1, acc}, sink, profile: profile)

    {decoder, h, n} =
      Enum.reduce(chunks, {decoder, :crypto.hash_init(:sha256), 0}, fn b, {d, h, n} ->
        {Cdm.Collection.feed(d, b), :crypto.hash_update(h, b), n + byte_size(b)}
      end)

    {:ok, {_, acc}} = Cdm.Collection.finish(decoder)
    {acc, %{"ndm_sha256" => hex(h), "ndm_byte_count" => n}}
  rescue
    e in ParseError -> fail(e)
  end

  defp produce(input, _, acc, emit) do
    unless Enumerable.impl_for(input), do: fail(:invalid_collection)
    {Enum.reduce(input, acc, emit), %{}}
  end

  defp ndm_member({name, result}, env) do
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

    case decode(name, bytes, result, env) do
      {%{"error" => e} = m, nil} -> {Map.merge(m, rejection(name, e)), nil}
      accepted -> accepted
    end
  end

  defp named_member({name, b}, env) when is_binary(name) and is_binary(b) do
    unless String.valid?(name), do: fail(:invalid_member)
    decode(String.normalize(name, :nfc), b, Cdm.decode(b, profile: env.profile), env)
  end

  defp named_member(_, _), do: fail(:invalid_member)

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
          env.analysis,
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

  # Encode before returning from the worker. Only the small sort key and
  # a reference-counted binary cross the process boundary for framed runs.
  defp prepare(u, framed) do
    ref = if framed, do: IO.iodata_to_binary(Encoding.canonical_json(u)), else: u
    {Events.compact(u, ref), Counts.diagnostics(u)}
  end

  defp store({m, nil}, _), do: entry(m, nil)
  defp store({m, payload}, nil), do: entry(m, payload)
  defp store({m, payload}, ctx), do: entry(m, spill(payload, ctx))

  def compact(u, ctx), do: spill(prepare(u, true), ctx)

  defp spill({{key, pair, t, r}, counts}, ctx) do
    size = byte_size(r.ref)
    pos = :counters.get(ctx.offset, 1)
    :ok = :file.write(ctx.file, r.ref)
    :counters.add(ctx.offset, 1, size)
    {{key, pair, t, %{r | ref: {pos, size}}}, counts}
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

    if env[:expected] && ref != env.expected["ref"], do: fail(:member_bytes_mismatch)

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
