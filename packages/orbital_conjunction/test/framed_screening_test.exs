defmodule Orbital.Conjunction.FramedScreeningTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction.Screening
  alias Orbital.Foundation.Epoch
  alias Orbital.Artifact.Encoding
  alias Orbital.Ccsds.{Cdm, Ndm, ParseError}

  @moduletag :tmp_dir
  setup do
    base =
      File.read!(Path.join(__DIR__, "../../orbital_ccsds/test/fixtures/cdm/b1c2-1.kvn"))
      |> String.replace("−", "-")

    {:ok, p} =
      Screening.Policy.parse(
        JSON.decode!(File.read!(Path.join(__DIR__, "fixtures/example_screening_policy.json")))
      )

    %{base: base, p: p, opts: [source: "stress", analysis_epoch: Epoch.new!(0, :tai)]}
  end

  defp field(b, k, v),
    do: String.replace(b, Regex.compile!("^" <> k <> "\\s*=.*$", "m"), k <> " = " <> v)

  @digests [
    event: "f503f667b7338658ef4acce1880cf7a56a155edc07110fcbcaef0873f20823c3",
    duplicates: "4cfac86e2ec1f1e07eb26f489d6473316cec60547b2d6281e7cdb3f22f8b5e84",
    conflict: "4a3d735b89f7b8d79b231bfaee526b6bb1346e198f6bd0ee9a412ab5f10cc206",
    distinct: "a554d3897bbd6049c507f4cec1a3dda49a73afe844b22263093e396adea5b5c4",
    mixed: "f39456c8e80e680e27ee3b356780bb0e5185a48427e2adcc30c7b9755c74589f",
    rejected: "059ff8cce535d4cba3c204cf06105ee01b586ee3336654e90b954055eb0c2830"
  ]
  defp files(base, kind) do
    for i <- 1..96 do
      id = Integer.to_string(i)
      b = field(base, "MESSAGE_ID", id)

      bytes =
        case kind do
          :event ->
            b

          :duplicates ->
            base

          :conflict ->
            if i == 96, do: base <> "\n", else: base

          :distinct ->
            String.replace(b, "12345", "obj" <> id)

          :mixed ->
            b = String.replace(b, "12345", "obj" <> Integer.to_string(div(i - 1, 2)))

            if rem(i, 2) == 0 do
              field(b, "CCSDS_CDM_VERS", "2.0")
              |> String.replace("\nTCA ", "\nCONJUNCTION_ID = event" <> id <> "\nTCA ")
            else
              b
            end

          :rejected ->
            "bad"
        end

      {id, bytes}
    end
  end

  test "pathological groups retain canonical identities across spill budgets and input order",
       c do
    :rand.seed(:exsss, {7, 8, 9})

    for {kind, digest} <- @digests do
      input = files(c.base, kind)

      assert {:ok, %{report: %{"report_sha256" => ^digest} = report, lock: lock}} =
               Screening.run(input, c.p, c.opts)

      for {{order, budget}, i} <-
            [
              {Enum.sort(input), 524_288},
              {Enum.reverse(input), 4096},
              {Enum.shuffle(input), 4096}
            ]
            |> Enum.with_index() do
        path = Path.join(c.tmp_dir, "#{kind}-#{i}")
        opts = c.opts ++ [sort_bytes: budget, workers: if(i == 2, do: 3, else: 1)]
        assert {:ok, %{lock: ^lock}} = Screening.run_to(Stream.map(order, & &1), c.p, opts, path)
        assert :ok = Screening.verify(path, sort_bytes: budget)

        assert Encoding.canonical_json(report) ==
                 Encoding.canonical_json(Screening.materialize(path))
      end
    end
  end

  test "bounded errors, duplicate names and failed replay never publish partial reports", c do
    path = Path.join(c.tmp_dir, "out")
    previous = Process.info(self(), :min_heap_size)
    input = files(c.base, :rejected)

    assert {:error, {:member_errors, %{counts: %{"rejected" => 96}, sample: sample}}} =
             Screening.run_to(input, c.p, c.opts ++ [on_member_error: :fail], path)

    assert Enum.map(sample, & &1["name"]) ==
             Enum.take(Enum.sort(Enum.map(input, &elem(&1, 0))), 64)

    assert {:error, :invalid_collection} = Screening.run_to(input ++ input, c.p, c.opts, path)

    assert {:error, :invalid_member} =
             Screening.run_to([:bad | input], c.p, c.opts ++ [workers: 3], path)

    assert File.ls!(c.tmp_dir) == []
    assert Process.info(self(), :min_heap_size) == previous
    {:ok, r} = Screening.run(input, c.p, c.opts)

    unread = Stream.map(input, fn _ -> flunk("read input before selection check") end)
    wrong = put_in(r.lock, ["selection", "policy_sha256"], "wrong")
    assert {:error, :policy_mismatch} = Screening.replay_to(unread, c.p, c.opts, wrong, path)

    assert {:error, :member_bytes_mismatch} =
             Screening.replay_to(tl(input), c.p, c.opts, r.lock, path)

    assert File.ls!(c.tmp_dir) == []
    assert {:ok, %{lock: lock}} = Screening.replay_to(input, c.p, c.opts, r.lock, path)
    assert lock == r.lock
    assert Process.info(self(), :min_heap_size) == previous
    assert {:error, :destination_exists} = Screening.run_to(input, c.p, c.opts, path)
  end

  test "verification rejects modified, noncanonical, missing, swapped or extra frames", c do
    path = Path.join(c.tmp_dir, "out")
    {:ok, _} = Screening.run_to([{"a", c.base}], c.p, c.opts, path)
    assert :ok = Screening.verify(path)

    for file <- ~w(ledger.ndjson events.ndjson updates.ndjson metadata.json) do
      stage = file |> Path.rootname() |> String.to_existing_atom()
      target = Path.join(path, file)
      b = File.read!(target)

      for replacement <- [
            " " <> b,
            b <> "\n",
            binary_part(b, 0, byte_size(b) - 1),
            String.replace(b, "a", "b"),
            File.read!(
              Path.join(
                path,
                if(file == "updates.ndjson", do: "ledger.ndjson", else: "updates.ndjson")
              )
            )
          ] do
        File.write!(target, replacement)
        assert {:error, {:invalid_screening_report, _}} = Screening.verify(path)
      end

      File.rm!(target)
      assert {:error, {:invalid_screening_report, ^stage}} = Screening.verify(path)
      File.write!(target, b)
    end

    meta = Path.join(path, "metadata.json")
    h = File.read!(meta) |> JSON.decode!() |> put_in(["streams", "events", "row_count"], 2)
    File.write!(meta, [Encoding.canonical_json(h), "\n"])
    assert {:error, {:invalid_screening_report, _}} = Screening.verify(path)
  end

  test "re-signing invalid summaries and assessments cannot bypass semantic validation", c do
    for {name, key} <- [{"events", "latest_member"}, {"updates", "tier"}] do
      path = Path.join(c.tmp_dir, name)
      {:ok, r} = Screening.run_to([{"a", c.base}], c.p, c.opts, path)
      [row] = Enum.to_list(Screening.rows(path, name))
      edited = Map.put(row, key, if(name == "updates", do: "high", else: "other"))
      bytes = IO.iodata_to_binary([Encoding.canonical_json(edited), "\n"])
      File.write!(Path.join(path, name <> ".ndjson"), bytes)
      digest = Screening.ReportSpec.digest(Screening.materialize(path))

      metadata =
        r.report
        |> Map.put("report_sha256", digest)
        |> put_in(["streams", name, "sha256"], Encoding.sha256_hex(bytes))
        |> put_in(["streams", name, "byte_count"], byte_size(bytes))

      File.write!(Path.join(path, "metadata.json"), [Encoding.canonical_json(metadata), "\n"])
      assert {:error, {:invalid_screening_report, _}} = Screening.verify(path)
    end
  end

  test "producer deviations use document lines for evidence and decoded content for identity",
       c do
    {:ok, m} = Cdm.decode(c.base)
    {:ok, xml} = Orbital.Ccsds.encode_ndm(%Ndm{messages: [m, m]})

    xml =
      Regex.replace(~r/<INTERNATIONAL_DESIGNATOR>[^<]+/, xml, "<INTERNATIONAL_DESIGNATOR>NONE")

    path = Path.join(c.tmp_dir, "producer")

    assert {:ok, _} =
             Screening.run_to({:ndm, [xml]}, c.p, c.opts ++ [cdm_profile: :producer], path)

    assert [a, b] = Enum.to_list(Screening.rows(path, "ledger"))
    assert a["status"] == "accepted" and b["status"] == "duplicate"
    assert hd(a["deviations"])["line"] < hd(b["deviations"])["line"]
    assert :ok = Screening.verify(path)
    assert [] == Screening.ReportSpec.issues(Screening.materialize(path))
  end

  test "XML members retain ordinals, local errors and raw document provenance", c do
    {:ok, m} = Cdm.decode(c.base)
    {:ok, xml} = Orbital.Ccsds.encode_ndm(%Ndm{messages: [m, m], comments: ["one", "two"]})
    xml = String.replace(xml, "<cdm ", "<cdm id=\"invalid\"><body/></cdm><cdm ", global: false)
    path = Path.join(c.tmp_dir, "xml")
    {:ok, r} = Screening.run({:ndm, [xml]}, c.p, c.opts)
    assert r.report["counts"]["members"] == %{"accepted" => 1, "duplicate" => 1, "rejected" => 1}
    assert r.report["dataset"]["provenance"]["ndm_sha256"] == Encoding.sha256_hex(xml)
    assert hd(r.report["members"])["name"] == "00000000000000000001"
    assert [] == Screening.ReportSpec.issues(r.report)
    chunks = for <<b <- xml>>, do: <<b>>

    assert {:ok, _} =
             Screening.replay_to({:ndm, chunks}, c.p, c.opts ++ [workers: 3], r.lock, path)

    assert :ok = Screening.verify(path)

    assert {:error, :screening_lock_mismatch} =
             Screening.replay({:ndm, [xml, "\n"]}, c.p, c.opts, r.lock)

    assert {:error, %ParseError{}} = Screening.run({:ndm, [xml, "<"]}, c.p, c.opts)
    changed = %{m | relative_comments: ["another comment"]}
    {:ok, conflict} = Orbital.Ccsds.encode_ndm(%Ndm{messages: [m, changed]})

    assert {:ok, %{report: %{"counts" => %{"members" => %{"conflict" => 2}}}}} =
             Screening.run({:ndm, [conflict]}, c.p, c.opts)
  end
end
