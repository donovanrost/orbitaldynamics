defmodule Orbital.Conjunction.Screening.Verify do
  @moduledoc false
  alias Orbital.Artifact.Spec.Validator
  alias Orbital.Conjunction.Screening.{Engine, Policy, ReportSpec, Sort, Transport}

  def run(path, opts) do
    {h, s, policy, ndm} = phase(:metadata, fn -> metadata(path, opts) end)

    for section <- [:ledger, :events, :updates] do
      phase(section, fn ->
        name = Atom.to_string(section)
        stream = Path.join(path, name <> ".ndjson") |> File.stream!(65536, [:raw])

        sha =
          Enum.reduce(stream, :crypto.hash_init(:sha256), fn b, h -> :crypto.hash_update(h, b) end)

        true = Engine.hex(sha) == h["streams"][name]["sha256"]
      end)
    end

    phase(:streams, fn ->
      Transport.workspace(System.tmp_dir!(), opts, fn ctx ->
        ctx = Map.put(ctx, :output, nil)
        rebuild(path, ctx, h, s, policy, ndm)
      end)
    end)
  catch
    {:invalid_screening_report, _} = reason -> {:error, reason}
  end

  defp metadata(path, opts) do
    h = Transport.metadata(path)
    s = h["selection"]
    {:ok, policy} = Policy.parse(h["policy"])

    true =
      s["policy_sha256"] == policy.digest and s["cdm_profile"] in ["strict", "producer"] and
        is_number(s["analysis_tai_s"])

    true =
      s["on_member_error"] in ["exclude", "fail"] and
        s["contract"] == "conjunction_screening_report.v4"

    true =
      h["dataset"]["kind"] == "conjunction_data_messages" and
        not Map.has_key?(h["dataset"], "members")

    true =
      is_integer(Keyword.get(opts, :sort_bytes, 524_288)) and
        Keyword.get(opts, :sort_bytes, 524_288) > 0

    {h, s, policy, ndm?(h["dataset"]["provenance"])}
  end

  defp rebuild(path, ctx, h, s, policy, ndm) do
    spec = ReportSpec.__spec__()
    member = child(spec, "members")
    update = spec |> child("events") |> child("updates")

    ledger = members(path, member, s["cdm_profile"], ndm)
    decoded = phase(:updates, fn -> join(path, ctx, ledger, update, policy) end)

    ledger =
      phase(:ledger, fn ->
        check_duplicates(decoded, ndm)
        Engine.dedup(decoded, ctx)
      end)

    env = %{policy: policy.fields, selection: s, verify: true, assumed: %{}}
    {expected, _} = phase(:events, fn -> Engine.finish(ledger, h["dataset"], env, ctx) end)

    for section <- [:ledger, :events, :updates] do
      name = Atom.to_string(section)
      if expected["streams"][name] != h["streams"][name], do: invalid(section)
    end

    if expected["report_sha256"] != h["report_sha256"], do: invalid(:digest)
    if expected !== h, do: invalid(:metadata)
    :ok
  end

  defp members(path, member, profile, ndm) do
    Transport.rows(path, "ledger")
    |> Stream.with_index(1)
    |> Stream.map(fn {m, i} ->
      phase(:ledger, fn ->
        if ndm do
          true = m["name"] == Engine.ordinal(i)

          if m["status"] == "rejected" do
            true =
              Map.take(m, ~w(byte_count sha256)) ==
                Engine.rejection(m["name"], m["error"])
          end
        end

        [] = Validator.issues(member, m)
        true = valid?(m, profile)
        {m["name"], 0, m}
      end)
    end)
  end

  defp join(path, ctx, ledger, update, policy) do
    updates =
      Transport.rows(path, "updates")
      |> Stream.map(fn u ->
        [] = Validator.issues(update, u)
        {u["member"], 1, Engine.compact(u, ctx)}
      end)

    Stream.concat(ledger, updates)
    |> Sort.sort(ctx)
    |> Sort.groups(
      &elem(&1, 0),
      fn {_, 0, m} -> {m, nil} end,
      fn {_, 1, payload}, {%{"status" => "accepted"} = m, nil} -> {m, payload} end,
      fn {m, payload} ->
        true = m["status"] == "accepted" == (payload != nil)

        if payload do
          {{_, _, _, r}, _} = payload
          u = Transport.read(ctx, r.ref) |> JSON.decode!()
          true = ReportSpec.valid_update?(u, policy.fields, m)
        end

        Engine.entry(m, payload)
      end
    )
    |> Sort.sort(ctx)
  end

  defp invalid(stage), do: throw({:invalid_screening_report, stage})

  defp phase(stage, fun) do
    fun.()
  rescue
    _ -> invalid(stage)
  catch
    {:screening, _} -> invalid(stage)
  end

  defp ndm?(%{"ndm_sha256" => digest, "ndm_byte_count" => n}) do
    true = Regex.match?(~r/\A[a-f0-9]{64}\z/, digest) and is_integer(n) and n > 0
    true
  end

  defp ndm?(provenance) do
    false = Map.has_key?(provenance, "ndm_sha256") or Map.has_key?(provenance, "ndm_byte_count")
    false
  end

  defp child(spec, name) do
    %{type: {:list_of, {:object, fields, _}, _}} = Enum.find(spec.fields, &(&1.name == name))
    %{spec | fields: fields, module: nil}
  end

  defp valid?(m, profile) do
    m["status"] == "duplicate" == Map.has_key?(m, "duplicate_of") and
      m["status"] == "rejected" == Map.has_key?(m, "error") and is_integer(m["byte_count"]) and
      m["byte_count"] >= 0 and
      Regex.match?(~r/\A[a-f0-9]{64}\z/, m["sha256"]) and
      if m["status"] == "rejected" do
        is_map(m["error"]) and not Map.has_key?(m, "deviations")
      else
        is_binary(m["originator"]) and is_binary(m["message_id"]) and
          ReportSpec.valid_entries?(m["deviations"], profile)
      end
  end

  defp check_duplicates(decoded, ndm) do
    Enum.reduce(decoded, nil, fn {k, _, _, {m, _}}, prev ->
      case prev do
        {^k, first} ->
          if m["status"] == "duplicate", do: true = ReportSpec.same_deviations?(first, m, ndm)
          prev

        _ ->
          {k, m}
      end
    end)
  end
end
