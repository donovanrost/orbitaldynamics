defmodule Orbital.Ccsds.OemStreamTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds
  alias Orbital.Ccsds.{Covariance, Ndm, Oem, ParseError}
  alias Oem.{Collector, Decoder, History, Segment}

  @head """
  CCSDS_OEM_VERS = 3.0
  CREATION_DATE = 2017-01-01T00:00:00
  ORIGINATOR = TEST
  """
  @meta """
  META_START
  OBJECT_NAME = TEST
  OBJECT_ID = A
  CENTER_NAME = EARTH
  REF_FRAME = EME2000
  TIME_SYSTEM = UTC
  START_TIME = 2016-12-31T23:59:59
  STOP_TIME = 2017-01-01T00:00:00
  META_STOP
  """
  @first "2016-12-31T23:59:59"
  @last "2017-01-01T00:00:00"
  @row @first <> " 1.0 2.0 3.0 4.0 5.0 6.0\n"
  @small @head <> @meta <> @row

  defp chunks(bytes, size) do
    Stream.unfold(bytes, fn
      "" ->
        nil

      rest ->
        n = min(size, byte_size(rest))
        <<piece::binary-size(^n), tail::binary>> = rest
        {piece, tail}
    end)
  end

  defp collect(input, decoder) do
    case Ndm.Decoder.reduce(input, nil, &Collector.event/2, decoder) do
      {:ok, acc} -> {:ok, Collector.finish(acc)}
      {:error, e} -> {:error, e.reason, e.line, e.keyword}
    end
  end

  test "every fixture has identical push, fold, file and whole input results" do
    paths =
      for glob <- ["g1[1234]", "orekit/{encoded,generated}/{g1[123],physical}"],
          path <- Path.wildcard(Path.join([__DIR__, "fixtures", glob <> ".{kvn,xml}"])),
          do: path

    assert length(paths) >= 14

    for bytes <- [@small | Enum.map(paths, &File.read!/1)] do
      expected = collect([bytes], Decoder.new())

      for size <- 1..12 do
        assert collect(chunks(bytes, size), Decoder.new()) == expected
      end
    end

    for path <- paths do
      assert Oem.decode_file(path) == Oem.decode(File.read!(path))
    end
  end

  test "comment attachment, repeated boundary and events across CRLF and BOM splits" do
    input =
      @small <>
        "COMMENT attached\n" <>
        @row <>
        "COMMENT second segment\n" <>
        String.replace(@meta, @first, @last) <> String.replace(@row, @first, @last)

    input = "\uFEFF" <> String.replace(input, "\n", "\r\n")

    assert [
             {:header, _},
             {:segment, 0, _, []},
             {:states, 0, _},
             {:comments, 0, ["attached"]},
             {:states, 0, _},
             {:segment_end, 0},
             {:segment, 1, _, ["second segment"]},
             {:states, 1, _},
             {:segment_end, 1}
           ] =
             Enum.to_list(Oem.stream(chunks(input, 1), batch_size: 1))

    assert {:ok, %{segments: [a, b]}} = Oem.decode(input)
    assert a.comments.samples == ["attached"]
    assert b.comments.metadata == ["second segment"]
    assert_raise ParseError, fn -> Enum.to_list(Oem.stream([input, "BAD\n"])) end
  end

  test "indexed mixed batches retain optional acceleration, original time labels and sparse covariance fields" do
    {:ok, m} = Oem.decode(@small)
    [s] = m.segments

    rows =
      for i <- 0..8 do
        pv = [@first <> ".00#{i}", 1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
        List.to_tuple(if rem(i, 2) == 0, do: pv, else: pv ++ [0.1, 0.2, 0.3])
      end

    covs =
      for {tag, frame} <- [{@first, nil}, {@last, "EME2000"}] do
        %Covariance{
          values: List.to_tuple(List.duplicate(0.0, 21)),
          epoch: tag,
          cov_ref_frame: frame,
          comments: ["note"]
        }
      end

    msg = %{m | segments: [Segment.new!(s.metadata, rows, covs)]}

    for format <- [:kvn, :xml] do
      {:ok, b} = Oem.encode(msg, format: format)
      assert {:ok, decoded} = Oem.decode(b, batch_size: 4)
      [seg] = decoded.segments
      assert Enum.to_list(seg.states) == rows
      assert Enum.slice(seg.states, 3, 3) == Enum.slice(rows, 3, 3)
      assert {:ok, _, 4_000_000_000_000} = History.time(seg.states, 4)
      assert :error == History.fetch(seg.states, 9)
      assert :error == History.fetch(seg.states, -1)
      assert {:ok, ^covs} = Oem.covariances(decoded, 0)
      assert {:ok, states} = Oem.states(decoded, 0)
      assert hd(states).epoch.scale == :tai
      assert hd(states).position_km == {1.0, 2.0, 3.0}
      assert {:error, :unknown_segment} = Oem.states(decoded, 1)
      for n <- 1..9, do: assert(collect(chunks(b, n), Decoder.new()) == {:ok, msg})
    end

    {:ok, xml} = Oem.encode(msg, format: :xml)
    units = String.replace(xml, "<CX_X>", "<CX_X units=\"km**2\">", global: false)
    {:ok, with_units} = Oem.decode(units)
    {:ok, [a, b]} = Oem.covariances(with_units, 0)
    assert a.units == %{"CX_X" => "km**2"}
    assert b.units == %{}
    assert {:ok, ^units} = Oem.encode(with_units, format: :xml)
  end

  test "short interior batches and oversized physical lines are rejected" do
    {:ok, m} = Oem.decode(@small <> @row <> @row, batch_size: 2)
    [seg] = m.segments
    {full, short} = seg.states.batches
    assert_raise ArgumentError, fn -> History.new(:states, seg.metadata, [full, short, full]) end
    assert_raise ArgumentError, fn -> History.new(:states, seg.metadata, [full, short]) end
    padding = :binary.copy(" ", 1_048_576)

    assert {:error, %ParseError{reason: :invalid_line, line: 1}} =
             Oem.reduce([padding, " "], nil, fn _, a -> a end)
  end

  test "exceptional counts remain exact in raw data" do
    for {tag, reason} <- [
          {"2016-366T23:59:60.5Z", :unrepresentable_utc_leap_second},
          {@first <> ".000000000000000001", :excess_epoch_precision}
        ] do
      {:ok, m} = Oem.decode(@head <> @meta <> String.replace(@row, @first, tag))
      [s] = m.segments
      assert {:error, ^reason} = History.time(s.states, 0)
      assert elem(Enum.at(s.states, 0), 0) == tag
      {:ok, xml} = Oem.encode(m, format: :xml)
      assert {:ok, ^m} = Oem.decode(xml)
    end
  end

  test "XML shortcut and generic grammar agree at every boundary and on unusual leaves" do
    {:ok, m} = Oem.decode(@small)
    {:ok, xml} = Oem.encode(m, format: :xml)
    generic = %{Decoder.new() | shortcut: nil}

    for i <- 0..byte_size(xml) do
      <<a::binary-size(^i), b::binary>> = xml
      assert collect([a, b], Decoder.new()) == {:ok, m}
    end

    for x <- [
          "<X>1.0</X>",
          "<X units='m'>1</X>",
          "<X> 1 </X>",
          "<X>&#49;</X>",
          "<X><![CDATA[1]]></X>",
          "<COMMENT>note</COMMENT><X>1</X>",
          "<X>bad</X>",
          "<X>1</X><X>0</X>",
          "<p:X xmlns:p='urn:ccsds:schema:ndmxml'>1</p:X>",
          "<X other='1'>1</X>"
        ] do
      b = String.replace(xml, "<X units=\"km\">1.0</X>", x)
      assert b != xml
      expected = collect([b], generic)
      assert collect([b], Decoder.new()) == expected
      assert collect(chunks(b, 1), Decoder.new()) == expected
    end

    [_, body] = :binary.split(xml, "?>")

    assert {:ok, %Orbital.Ccsds.Ndm{messages: [^m, ^m]}} =
             Ccsds.decode_ndm("<ndm>" <> body <> body <> "</ndm>")
  end
end
