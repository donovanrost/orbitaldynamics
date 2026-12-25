defmodule Orbital.Ccsds.TdmStreamTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.{ParseError, Tdm}
  alias Orbital.Ccsds.Tdm.{Decoder, Collector, Segment}

  @fixtures Path.join(__DIR__, "fixtures")
  @errors %{
    "tdm/e07.kvn" => {:invalid_epoch, 11, "CREATION_DATE"},
    "tdm/e10.kvn" => {:invalid_epoch, 25, "TRANSMIT_FREQ_1"},
    "tdm/e16.kvn" => {:invalid_epoch, 5, "CREATION_DATE"},
    "tdm/e17.kvn" => {:unknown_keyword, 12, "EPHEMERIS_NAME"}
  }

  defp chunks(bytes, n) do
    Stream.unfold(bytes, fn
      "" -> nil
      <<part::binary-size(^n), rest::binary>> -> {part, rest}
      tail -> {tail, ""}
    end)
  end

  defp fold(input, opts \\ []) do
    with {:ok, acc} <- Tdm.reduce(input, nil, &Collector.event/2, opts) do
      {:tdm, h, segments} = Collector.finish(acc)
      {:ok, %Tdm{header: h, segments: segments}}
    end
  end

  defp digest(data), do: Base.encode16(:crypto.hash(:sha256, data), case: :lower)

  test "all exchange and printed examples match the original models and errors at every granularity" do
    paths =
      for pattern <- ~w(tdm/*.{xml,kvn} orekit/*/tdm*.{xml,kvn}),
          path <- Path.wildcard(Path.join(@fixtures, pattern)),
          do: path

    assert length(paths) == 30

    hashes =
      for path <- Enum.sort(paths) do
        name = Path.relative_to(path, @fixtures)
        bytes = File.read!(path)
        expected = Tdm.decode(bytes)
        assert Tdm.decode_file(path) == expected

        for size <- [1, 2, 3, 7, 61, 4096, byte_size(bytes)] do
          assert fold(chunks(bytes, size), batch_size: 3) == expected, "#{name}, chunk #{size}"
        end

        case expected do
          {:ok, m} ->
            assert {:ok, ^m} = Orbital.Ccsds.decode(bytes)
            name <> " " <> digest(:erlang.term_to_binary(m, [:deterministic])) <> "\n"

          {:error, e} ->
            assert {e.reason, e.line, e.keyword} == Map.fetch!(@errors, name)
            ""
        end
      end

    # One digest of the sorted file names and deterministic model digests.
    assert digest(hashes) == "303c3124372350d247c8b49ee3eabc2599ad4c87db0486076b4345f3ba070318"
  end

  defp model(n) do
    rows =
      for i <- 1..n,
          do: {"RANGE", "2020-001T00:00:00." <> String.pad_leading(to_string(i), 6, "0"), i * 1.0}

    seg = %Segment{
      metadata: %{"TIME_SYSTEM" => "UTC", "PARTICIPANT_1" => "T & L"},
      comments: %{metadata: ["pass"], data: ["rows"]},
      observations: rows
    }

    %Tdm{
      header: %Orbital.Ccsds.Header{
        version: "2.0",
        creation_date: "2020-001T00:00:00",
        originator: "TEST"
      },
      segments: [seg, seg]
    }
  end

  @tag :tmp_dir
  test "large segments reset order and flush partial batches in every interface", %{tmp_dir: dir} do
    m = model(10000)

    for format <- [:kvn, :xml] do
      {:ok, bytes} = Tdm.encode(m, format: format)
      path = Path.join(dir, "pass")
      File.write!(path, bytes)
      assert {:ok, ^m} = Tdm.decode_file(path)
      assert {:ok, ^m} = Tdm.decode(bytes)

      for size <- [113, 1633, 32749] do
        assert {:ok, ^m} = fold(chunks(bytes, size), format: format, batch_size: 127)
      end

      events = Enum.to_list(Tdm.stream(chunks(bytes, 1559), batch_size: 1024))

      assert [
               {:header, _},
               {:segment, 0, %Segment{observations: [], comments: %{metadata: ["pass"]}} = seg}
               | _
             ] = events

      assert Tdm.tracking(seg).participants[1] == "T & L"

      for i <- [0, 1] do
        assert for({:observations, ^i, batch} <- events, do: length(batch)) ==
                 List.duplicate(1024, 9) ++ [784]

        assert {:segment_end, i, ["rows"]} in events
      end

      assert {m.header, Enum.reverse(m.segments)} == Enum.reduce(events, nil, &Collector.event/2)
    end
  end

  test "a pushed chunk emits validated metadata and batches before EOF" do
    for format <- [:xml, :kvn] do
      {:ok, bytes} = Tdm.encode(model(2), format: format)
      stop = if format == :xml, do: "</metadata>", else: "META_STOP\n"
      [head, rest] = :binary.split(bytes, stop)
      sink = fn e, a -> [e | a] end

      assert {:ok, d, [{:segment, 0, _}, {:header, _}]} =
               Decoder.feed(Decoder.new(batch_size: 1), head <> stop, [], sink)

      assert {:ok, d, []} = Decoder.feed(d, "", [], sink)
      assert {:ok, d, events} = Decoder.feed(d, rest, [], sink)
      assert {:ok, ^events} = Decoder.finish(d, events, sink)
      assert length(events) == 7

      assert [{:header, _}] =
               Stream.concat([head <> stop], Stream.repeatedly(fn -> flunk("read ahead") end))
               |> Tdm.stream()
               |> Enum.take(1)
    end
  end

  test "errors locate the second segment across split keywords, epochs and flushed batches" do
    for format <- [:kvn, :xml],
        {replacement, reason} <- [
          {"000001", :duplicate_epoch},
          {"000000", :unordered_epoch},
          {"00000X", :invalid_epoch}
        ] do
      {:ok, bytes} = Tdm.encode(model(2), format: format)
      [a, b, c] = :binary.split(bytes, ".000002", [:global])
      bad = a <> ".000002" <> b <> "." <> replacement <> c

      line =
        length(:binary.split(a <> ".000002" <> b, "\n", [:global])) +
          if(format == :xml, do: 1, else: 0)

      assert {:error,
              %ParseError{reason: ^reason, segment: 1, line: ^line, keyword: "RANGE"} = error} =
               Tdm.decode(bad)

      for size <- [1, 3, 43, 201] do
        assert {:error, ^error} = fold(chunks(bad, size), batch_size: 1)
      end

      assert_raise ParseError, fn -> Enum.to_list(Tdm.stream(chunks(bad, 11))) end
    end
  end

  test "split BOM, line endings, UTF-8, references, markup and attributes" do
    for format <- [:kvn, :xml] do
      {:ok, bytes} = Tdm.encode(model(2), format: format)

      bytes =
        if format == :xml,
          do: String.replace(bytes, "T &amp; L", "T <!-- x --><?ok?>&amp; <![CDATA[L]]>"),
          else: bytes

      bytes = String.replace(bytes, "TEST", "TÉST")
      {:ok, m} = Tdm.decode(bytes)

      for ending <- if(format == :xml, do: ["\r\n", "\r"], else: ["\r\n", "\n\r", "\r"]) do
        input = "\uFEFF" <> String.replace(bytes, "\n", ending)
        assert {:ok, ^m} = fold(chunks(input, 1), batch_size: 1)
      end

      assert {:error, %ParseError{segment: 1}} =
               fold(chunks(binary_part(bytes, 0, byte_size(bytes) - 6), 3))
    end
  end

  test "bounded carry and comment budgets, including empty comments after flush" do
    {:ok, bytes} = Tdm.encode(model(2))
    [head, tail] = :binary.split(bytes, "DATA_START\n")
    prefix = head <> "DATA_START\n"

    assert {:error, %{reason: :invalid_line, segment: 0}} =
             fold(Stream.concat([prefix], Stream.repeatedly(fn -> "x" end)))

    assert {:error, %{keyword: "COMMENT", reason: :comment_limit, segment: 0}} =
             fold([prefix, :binary.copy("COMMENT\n", 16385)])

    [a, b] = :binary.split(tail, "RANGE = 2020-001T00:00:00.000002")

    assert {:error, %{reason: :unexpected_comment}} =
             fold([prefix, a, "COMMENT late\n", b], batch_size: 1)

    {:ok, xml} = Tdm.encode(model(1), format: :xml)
    [head, _] = :binary.split(xml, "<data>")

    for token <- ["<COMMENT>", "<!--", "<?pi ", "<![CDATA[", "<x a=\"", "</data "] do
      assert {:error, %{reason: :invalid_xml, segment: 0}} =
               fold([head <> "<data>" <> token | List.duplicate(:binary.copy("a", 4096), 257)])
    end

    large = "<COMMENT>" <> :binary.copy("x", 524_289) <> "</COMMENT>"

    assert {:error, %{reason: :comment_limit, keyword: "COMMENT"}} =
             fold([head <> "<data>", large, large])
  end

  test "XML reports the same context for a bad header or a malformed first child" do
    {:ok, xml} = Tdm.encode(model(1), format: :xml)

    for {bad, index} <- [
          {String.replace(xml, "<CREATION_DATE>2020", "<CREATION_DATE>bad"), nil},
          {String.replace(xml, "<COMMENT>pass", "<COM MENT>pass"), 0},
          {String.replace(xml, "</EPOCH>", "<'EPOCH>"), 0},
          {String.replace(xml, "<metadata>", "<data>"), 0}
        ] do
      assert {:error, %ParseError{segment: ^index}} = expected = Tdm.decode(bad)
      assert fold(chunks(bad, 1)) == expected
    end
  end

  test "long retained fields are independent of the supplied binary" do
    large = :binary.copy("a", 90)
    phase = :binary.copy("9", 90)
    m = model(1)
    [seg | _] = m.segments

    seg = %{
      seg
      | metadata: Map.put(seg.metadata, "PARTICIPANT_1", large),
        comments: %{data: [large]},
        observations: [{"RECEIVE_PHASE_CT_1", "2020-001T00:00:00", phase}]
    }

    for format <- [:kvn, :xml] do
      {:ok, bytes} = Tdm.encode(%{m | segments: [seg]}, format: format)
      assert {:ok, %{segments: [decoded]}} = Tdm.decode(bytes)
      [{_, _, count}] = decoded.observations

      for text <- [decoded.metadata["PARTICIPANT_1"], hd(decoded.comments.data), count] do
        assert :binary.referenced_byte_size(text) == byte_size(text)
      end
    end
  end

  test "indented observations preserve lines, including mixed spaces and tabs" do
    m = model(2)
    {:ok, bytes} = Tdm.encode(m, format: :xml)

    for indent <- ["        ", "\t \t"] do
      xml = String.replace(bytes, "\n<", "\n" <> indent <> "<")
      assert {:ok, ^m} = Tdm.decode(xml)
      assert {:ok, ^m} = fold(chunks(xml, 1))
      bad = String.replace(xml, "<RANGE>2.0", "<RANGE>bad")
      [prefix, _] = :binary.split(bad, "<RANGE>bad")
      line = 1 + length(:binary.matches(prefix, "\n"))

      assert {:error, %{line: ^line, segment: 0, keyword: "RANGE", reason: :invalid_number}} =
               error = Tdm.decode(bad)

      assert fold(chunks(bad, 1)) == error
    end
  end

  test "the binary collector restores the caller's GC setting on every exit" do
    setting = fn -> elem(Process.info(self(), :garbage_collection), 1)[:min_bin_vheap_size] end
    before = setting.()
    {:ok, xml} = Tdm.encode(model(1), format: :xml)
    input = xml <> :binary.copy(" ", 1_000_000)
    assert {:ok, _} = Tdm.decode(input)
    assert setting.() == before
    assert {:error, %ParseError{}} = Tdm.decode(input <> "bad")
    assert setting.() == before
    assert_raise ArgumentError, fn -> Tdm.decode(input, batch_size: 0) end
    assert setting.() == before
    assert {:error, :enoent} = Tdm.decode_file(Path.join(@fixtures, "missing-file"))
  end
end
