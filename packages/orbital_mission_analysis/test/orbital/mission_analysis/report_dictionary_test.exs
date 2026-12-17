defmodule Orbital.MissionAnalysis.ReportDictionaryTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Encoding
  alias Orbital.MissionAnalysis.ReportStream
  alias Orbital.MissionAnalysis.ReportStream.{Blocks, Dictionary, InputDigest}

  defp term(0), do: Enum.random([1, 1.0, -0.0, 0.0, :null, false, true, "星", ""])

  defp term(depth) do
    case :rand.uniform(4) do
      1 -> term(0)
      2 -> for _ <- 1..(:rand.uniform(5) - 1)//1, do: term(depth - 1)
      3 -> Map.new(1..(:rand.uniform(5) - 1)//1, &{"α#{&1}", term(depth - 1)})
      4 -> List.duplicate(term(depth - 1), 3)
    end
  end

  defp report(extra) do
    Map.merge(
      %{
        "format" => "mission_analysis.v1",
        "activities" => [],
        "opportunities" => [],
        "selection_decisions" => []
      },
      extra
    )
  end

  defp publish(path, report) do
    File.open!(path, [:write], fn io ->
      ReportStream.finish(report, &Function.identity/1, &IO.binwrite(io, &1), nil)
    end)
  end

  @tag :tmp_dir
  test "nested JSON, mixed numeric types, repeated subtrees and chunk boundaries", %{tmp_dir: dir} do
    :rand.seed(:exsss, {31, 7, 199})
    path = Path.join(dir, "test")
    samples = for _ <- 1..800, do: term(5)
    modes = Map.new(1..2084, &{"request-#{&1}", "reflecting"})
    assets = Map.new(1..10, &{"asset-#{&1}", %{"activity_modes" => modes}})

    input =
      report(%{
        "samples" => samples,
        "assets" => assets,
        "attitude_planning" => :null,
        "mixed" => [0.0, -0.0, 1, 1.0, List.duplicate("λ", 50_000), [], %{}]
      })

    publish(path, input)
    assert ReportStream.read!(path) === input
    assert length(String.split(File.read!(path), "reflecting")) == 2
  end

  test "shared default with sparse index overrides and strict scalar identity" do
    values =
      Map.new(1..80, &{"q#{&1}", "reflecting"})
      |> Map.merge(%{"q2" => "park", "q6" => 1.0, "q7" => 1})

    {wire, d} = Dictionary.encode(values, %Dictionary{})
    assert [-3, keys, "reflecting" | changes] = wire
    assert length(keys) == 80 and length(changes) == 6
    {ref, _} = Dictionary.encode(values, d)
    assert [-2, 0] == ref
    assert {^values, reader} = Dictionary.decode(wire, %Dictionary{})
    assert {^values, _} = Dictionary.decode(ref, reader)
  end

  test "rejects invalid shapes, overrides and undefined or forward references" do
    for bad <- [
          [["a", "a"], 1, 2],
          [["b", "a"], 1, 2],
          [[1], 1],
          [["a"]],
          [[], 1],
          [0, 1],
          [-2, 0],
          [-2, -1],
          [-1, [-2, 0]],
          [-3, ["a"], 0, 1, 1],
          [-3, ["a"], 0, 0, 1, 0, 2],
          [-3, ["a"], [], 0, 1],
          [-3, ["a"], 0, 0]
        ] do
      assert_raise ArgumentError, ~r/report dictionary/, fn ->
        Dictionary.decode(bad, %Dictionary{})
      end
    end
  end

  test "limits the expanded weight of both references and scalar defaults" do
    text = String.duplicate("x", 131_072)
    {_, dict} = Dictionary.decode([-1, String.duplicate("x", 4094)], %Dictionary{})

    assert_raise ArgumentError, ~r/expanded frame/, fn ->
      Dictionary.decode([-1 | List.duplicate([-2, 0], 4096)], dict)
    end

    keys = Enum.sort(Enum.map(1..128, &Integer.to_string/1))

    assert_raise ArgumentError, ~r/expanded frame/, fn ->
      Dictionary.decode([-3, keys, text], %Dictionary{})
    end
  end

  @tag :tmp_dir
  test "checks source study and both policy echoes even with valid file checksums", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "test")
    policy = %{"assets" => %{"a" => %{"activity_modes" => %{"q" => "park"}}}}
    study = %{"path_constraints" => policy}

    input =
      report(%{
        "attitude_study_configuration" => study,
        "evidence_replay" => %{"study_sha256" => Encoding.content_digest(study)},
        "assumptions" => %{"attitude" => study},
        "attitude_planning" => %{"path_constraints" => %{"policy" => policy}}
      })

    publish(path, input)
    assert ReportStream.read!(path) === input
    File.write!(path, Regex.replace(~r/"weight":\d+/, File.read!(path), ~s("weight":0)))
    assert_raise ArgumentError, ~r/report trailer/, fn -> ReportStream.read!(path) end

    for {keys, error} <- [
          {~w(attitude_study_configuration), ~r/study digest/},
          {~w(assumptions attitude path_constraints), ~r/policy digest/},
          {~w(attitude_planning path_constraints policy), ~r/policy digest/}
        ] do
      publish(path, put_in(input, keys, %{}))
      assert_raise ArgumentError, error, fn -> ReportStream.read!(path) end
    end
  end

  test "ordered blocks restore interleaved decisions and evidence for idle assets" do
    rows =
      for {asset, i} <- Enum.with_index(~w(b a c b c a)),
          do: %{"asset_id" => asset, "number" => i}

    report =
      report(%{
        "selection_decisions" => rows,
        "activities" => Enum.reverse(rows),
        "attitude_planning" => %{
          "transitions" => rows,
          "standby_certificates" => %{"idle" => [1, 2]}
        }
      })

    {head, groups, counts} = Blocks.split(report)
    blocks = groups |> Enum.concat() |> Enum.chunk_every(2)
    frames = Enum.to_list(Blocks.encode(blocks, 3))
    assert frames == Enum.to_list(Blocks.encode(blocks, 1))

    initial = %{
      dict: %Dictionary{},
      mode: :head,
      blocks: %{},
      block_counts: %{},
      counts: %{"activities" => 0, "selection_decisions" => 0}
    }

    state =
      Enum.reduce(frames, initial, fn {line, _}, state ->
        Blocks.accept(:json.decode(line)["block"], state)
      end)

    assert state.block_counts == counts
    assert state.counts == %{"activities" => 6, "selection_decisions" => 6}
    assert Blocks.restore(head, state.blocks) === report

    assert_raise ArgumentError, ~r/missing report ordinal/, fn ->
      Blocks.restore(head, Map.update!(state.blocks, "activities", &Map.delete(&1, 1)))
    end
  end

  test "streamed study and policy checksums match canonical expanded inputs" do
    common = %{"request-α" => "survey", "request-2" => "reflecting"}

    assets =
      [common, %{}, Map.delete(common, "request-2"), common, Map.put(common, "request-2", "park")]
      |> Enum.with_index()
      |> Map.new(fn {modes, i} ->
        {"asset-#{i}", %{"activity_modes" => modes, "rules" => [%{"value" => 1.0}]}}
      end)

    for policy <- [%{}, %{"assets" => %{}}, %{"assets" => assets, "flags" => [true, :null, 1]}] do
      study = %{"path_constraints" => policy, "attitude" => %{"assets" => assets}, "z" => []}
      assert InputDigest.study(study) == Encoding.content_digest(study)
      assert InputDigest.policy(policy) == Encoding.content_digest(policy)
    end
  end

  @tag :tmp_dir
  test "rejects duplicate fields and gapped lists even with a valid stream checksum", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "test")
    publish(path, report(%{}))
    [header | lines] = File.stream!(path) |> Enum.to_list()
    trailer = :json.decode(List.last(lines))

    for {kind, chunks, error} <- [
          {"map",
           [%{"chunk" => true, "value" => [["a"], 1]}, %{"chunk" => true, "value" => [0, 2]}],
           ~r/duplicate/},
          {"list", [%{"offset" => 0, "value" => [-1, 1]}, %{"offset" => 0, "value" => [-1, 2]}],
           ~r/duplicate/},
          {"list", [%{"offset" => 1, "value" => [-1, false]}], ~r/missing report list index/}
        ] do
      contents = [
        header
        | Enum.map([%{"container" => kind} | chunks], fn record ->
            [:json.encode(Map.put(record, "path", ["test"])), "\n"]
          end)
      ]

      weight = if kind == "map", do: 8, else: length(chunks) * 2
      trailer = %{trailer | "sha256" => Encoding.sha256_hex(contents), "weight" => weight}
      File.write!(path, [contents, :json.encode(trailer), "\n"])
      assert_raise ArgumentError, error, fn -> ReportStream.read!(path) end
    end
  end

  test "an indivisible table row exceeding the expansion limit fails on write" do
    row = %{"asset_id" => "a", "evidence" => String.duplicate("x", 16_777_216)}
    input = report(%{"selection_decisions" => [row]})

    assert_raise ArgumentError, ~r/expanded frame too large/, fn ->
      ReportStream.finish(input, &Function.identity/1, fn _ -> :ok end, nil)
    end
  end

  test "shape saturation and both reference generations stay synchronized" do
    wide = Map.new(1..256, &{"request-#{&1}", "reflecting"})
    text = String.duplicate("x", 4000)

    rows =
      Stream.concat([
        Stream.map(1..257, &Map.put(wide, "request-1", &1)),
        Stream.map(1..4100, &%{"key-#{&1}" => text}),
        [Map.put(wide, "request-1", 257), %{"key-4100" => text}]
      ])

    {writer, reader} =
      Enum.reduce(rows, {%Dictionary{}, %Dictionary{}}, fn value, {writer, reader} ->
        {wire, writer} = Dictionary.encode(value, writer)
        {^value, reader} = Dictionary.decode(wire, reader)
        {writer, reader}
      end)

    assert writer.total == reader.total
    assert map_size(reader.shapes) == 4096
    assert map_size(elem(reader.large, 0)) == 1
    assert map_size(elem(reader.small, 0)) < 2100
  end
end
