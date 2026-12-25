defmodule Orbital.Ccsds.TdmTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds
  alias Orbital.Ccsds.{Tdm, ParseError, Epoch}
  defp read(path), do: File.read!(Path.join([__DIR__, "fixtures", path]))
  @t "2020-001T00:00:00"
  defp basic(meta \\ "", rows \\ "RANGE = #{@t} 1.0") do
    Enum.join(
      [
        "CCSDS_TDM_VERS = 2.0",
        "CREATION_DATE = #{@t}",
        "ORIGINATOR = TEST",
        "META_START",
        "TIME_SYSTEM = UTC",
        "PARTICIPANT_1 = TEST"
      ] ++
        if(meta == "", do: [], else: [meta]) ++ ["META_STOP", "DATA_START", rows, "DATA_STOP"],
      "\n"
    )
  end

  test "printed Annex E examples survive both formats or identify their printed defect" do
    errors = %{
      7 => {:invalid_epoch, "CREATION_DATE"},
      10 => {:invalid_epoch, "TRANSMIT_FREQ_1"},
      16 => {:invalid_epoch, "CREATION_DATE"},
      17 => {:unknown_keyword, "EPHEMERIS_NAME"}
    }

    for i <- 1..23 do
      [path] =
        Path.wildcard(
          Path.join([
            __DIR__,
            "fixtures",
            "tdm",
            "e#{String.pad_leading(to_string(i), 2, "0")}.*"
          ])
        )

      bytes = File.read!(path)

      if error = errors[i] do
        {reason, k} = error
        assert {:error, %ParseError{reason: ^reason, keyword: ^k, line: line}} = Tdm.decode(bytes)
        assert is_integer(line)
      else
        assert {:ok, m} = Ccsds.decode(bytes)

        for format <- [:kvn, :xml] do
          assert {:ok, out} = Tdm.encode(m, format: format)
          assert {:ok, ^m} = Tdm.decode(out)
        end
      end
    end

    corrected =
      read("tdm/e10.kvn")
      |> String.replace("04:10:0000", "04:10:00.0000")

    assert {:ok, %{segments: [s]}} = Tdm.decode(corrected)
    assert %{mode: :single_diff, path_1: [1, 2], path_2: [1, 3]} = Tdm.tracking(s)
  end

  test "both versions and encodings preserve labels, absences, counts and time precision" do
    {:ok, m} = Tdm.decode(basic("MODE = sequential\nPARTICIPANT_2 = TDRS 10\nPATH = 1,2,1"))

    for format <- [:kvn, :xml], v <- ["1.0", "2.0"] do
      assert {:ok, bytes} = Tdm.encode(m, format: format, version: v)
      assert {:ok, msg} = Tdm.decode(bytes)
      assert msg.header.version == v
      assert [s] = msg.segments
      assert s.metadata == hd(m.segments).metadata

      assert %{
               path_type: :two_way,
               timetag_ref: nil,
               integration_ref: nil,
               range_units: :km,
               data_quality: :raw,
               freq_offset: +0.0,
               receive_delays: %{2 => +0.0}
             } = Tdm.tracking(s)

      assert Tdm.same_participant?("Tdrs__ 10", s.metadata["PARTICIPANT_2"])
    end

    t = @t <> ".00000000000000001"
    phase = "-21525520150.052719000"
    count = 1_234_567_890_123_456_789_012_345_678_901_234_567_890

    {:ok, m} =
      Tdm.decode(basic("", "RECEIVE_PHASE_CT_1 = #{t} #{phase}\nDOPPLER_COUNT = #{t} #{count}"))

    assert Tdm.series(hd(m.segments), "RECEIVE_PHASE_CT_1") == [{t, phase}]

    for format <- [:kvn, :xml] do
      {:ok, out} = Tdm.encode(m, format: format)
      assert {:ok, ^m} = Tdm.decode(out)
      assert {:error, %ParseError{reason: :unsupported_version}} = Tdm.encode(m, version: "1.0")
    end

    {:ok, xml} = Tdm.encode(m, format: :xml)
    assert {:ok, ^m} = Tdm.decode(String.replace(xml, to_string(count), "#{count}00.0E-2"))

    for lexeme <- [".7E1", "+7.", "70.0E-1"] do
      assert {:ok, %{segments: [segment]}} =
               Tdm.decode(String.replace(xml, to_string(count), lexeme))

      assert [{^t, 7}] = Tdm.series(segment, "DOPPLER_COUNT")
    end

    assert {:error, %ParseError{reason: :invalid_number}} =
             Tdm.decode(String.replace(xml, to_string(count), "#{count}.00000001"))
  end

  test "timing uses exact scale, ordinal/calendar equivalence and UTC leap order" do
    rows =
      "RANGE = 2016-12-31T23:59:59.999 1\nRANGE = 2016-366T23:59:60.9 2\nRANGE = 2017-001T00:00:00 3"

    assert {:ok, _} = Tdm.decode(basic("", rows))

    assert {:error, %ParseError{reason: :duplicate_epoch}} =
             Tdm.decode(basic("", "RANGE = #{@t}.1 0\nRANGE = 2020-01-01T00:00:00.100Z 0"))

    bytes =
      basic("START_TIME = #{@t}Z", "RANGE = 2019-001T00:00:00 1")
      |> String.replace("SYSTEM = UTC", "SYSTEM = SCLK")

    assert {:ok, %{segments: [s]}} = Tdm.decode(bytes)
    assert {:error, {:unconvertible_time_system, "SCLK"}} = Tdm.to_epoch(s, @t)
  end

  test "invalid tracking records, metadata, version, ordering and placement carry a line" do
    for {text, reason, line} <- [
          {basic("TIME_SYSTEM = GPS"), :duplicate_keyword, 7},
          {basic("TBD = value"), :unknown_keyword, 7},
          {basic("COMMENT late"), :unexpected_comment, 7},
          {basic("TRANSMIT_DELAY_2 = 0"), :unknown_participant, 8},
          {basic("MODE = SEQUENTIAL\nPATH = 1,2"), :unknown_participant, 9},
          {basic("MODE = SEQUENTIAL\nPATH = 1, 1"), :invalid_path, 9},
          {basic("MODE = SINGLE_DIFF\nPATH = 1,1"), :invalid_path, 9},
          {basic("INTERPOLATION = LINEAR"), :missing_keyword, 8},
          {basic("CORRECTION_RANGE = 0"), :missing_keyword, 8},
          {basic("DATA_TYPES = NO_SUCH_TYPE"), :invalid_data_types, 8},
          {basic("DATA_TYPES = RCS"), :undeclared_data_type, 10},
          {basic("MODE = SINGLE_DIFF\nPATH_1 = 1,1\nPATH_2 = 1,1"), :missing_keyword, 12},
          {basic("START_TIME = 2021-001T00:00:00"), :epoch_out_of_span, 10},
          {basic("STOP_TIME = 2019-001T00:00:00\nSTART_TIME = #{@t}"), :invalid_span, 9},
          {basic("INTEGRATION_INTERVAL = 0"), :invalid_value, 7},
          {basic("DOPPLER_COUNT_SCALE = 0"), :invalid_value, 7},
          {basic("TRANSMIT_DELAY_1 = -1"), :invalid_value, 7},
          {basic("ANGLE_TYPE = OTHER"), :invalid_value, 7},
          {basic("", ""), :missing_observation, 10},
          {basic("", "RANGE = bad_epoch 0"), :invalid_epoch, 9},
          {basic("", "RANGE = #{@t} 1 [km]"), :invalid_number, 9},
          {basic("", "ANGLE_1 = #{@t} 360"), :invalid_value, 9},
          {basic("", "RHUMIDITY = #{@t} -1"), :invalid_value, 9},
          {basic("", "TRANSMIT_FREQ_2 = #{@t} 1"), :unknown_participant, 9},
          {basic("", "TRANSMIT_FREQ_1 = #{@t} 0"), :invalid_value, 9},
          {basic("", "DOPPLER_COUNT = #{@t} 1.0"), :invalid_number, 9},
          {basic("", "TRANSMIT_PHASE_CT_1 = #{@t} 1.0E1"), :invalid_value, 9},
          {basic("", "RANGE = #{@t} 0\nRANGE = 2019-365T23:59:59 1"), :unordered_epoch, 10},
          {basic("", "RANGE = #{@t} 0\nCOMMENT late"), :unexpected_comment, 10},
          {String.replace(basic(), "2.0", "3.0", global: false), :unsupported_version, 1},
          {String.replace(basic(), "PARTICIPANT_1", "PARTICIPANT_2"), :missing_keyword, 7},
          {String.replace(basic(), "DATA_START\n", ""), :unexpected_block, 8},
          {String.replace(basic(), "DATA_STOP", ""), :missing_keyword, 9}
        ] do
      assert {:error, %ParseError{reason: ^reason, line: ^line}} = Tdm.decode(text)
    end
  end

  test "unqualified paths retain their shape and transmit epochs can precede reception" do
    for path <- ["PATH = 1,2", "PATH_1 = 1,2\nPATH_2 = 2,1"] do
      assert {:ok, _} = Tdm.decode(basic("PARTICIPANT_2 = OTHER\n" <> path))
    end

    for path <- ["PATH_1 = 1,2", "PATH_2 = 1,2", "PATH = 1,2\nPATH_1 = 1,2\nPATH_2 = 2,1"] do
      assert {:error, %ParseError{reason: :invalid_path, line: line}} =
               Tdm.decode(basic("PARTICIPANT_2 = OTHER\n" <> path))

      assert is_integer(line)
    end

    for key <- ~w(TRANSMIT_FREQ_1 TRANSMIT_FREQ_RATE_1 TRANSMIT_PHASE_CT_1) do
      assert {:ok, _} = Tdm.decode(basic("START_TIME = 2020-002T00:00:00", "#{key} = #{@t} 1.0"))
    end

    assert {:error, %ParseError{reason: :epoch_out_of_span, line: 10}} =
             Tdm.decode(basic("START_TIME = 2020-002T00:00:00"))
  end

  test "ordinary doubles are written with the standard's sixteen-digit precision" do
    {:ok, msg} = Tdm.decode(basic())
    value = 0.1 + 0.2
    msg = %{msg | segments: [%{hd(msg.segments) | observations: [{"RANGE", @t, value}]}]}

    for format <- [:xml, :kvn] do
      {:ok, out} = Tdm.encode(msg, format: format)
      assert out =~ "3.000000000000000e-01"
      {:ok, %{segments: [segment]}} = Tdm.decode(out)
      [{_, _, rounded}] = segment.observations
      assert_in_delta rounded, value, :math.pow(2, -54)
    end
  end

  test "version and observation domains are checked in both syntaxes" do
    {:ok, msg} = Tdm.decode(basic("", "DOPPLER_COUNT = #{@t} 7"))

    for format <- [:kvn, :xml] do
      {:ok, out} = Tdm.encode(msg, format: format)

      assert {:error, %ParseError{reason: :unsupported_version, line: line}} =
               Tdm.decode(String.replace(out, "2.0", "1.0", global: false))

      assert is_integer(line)
    end

    {:ok, msg} = Tdm.decode(basic("", "RECEIVE_FREQ_1 = #{@t} 7"))
    {:ok, out} = Tdm.encode(msg, format: :xml)

    assert {:error, %ParseError{reason: :unknown_participant, line: line}} =
             Tdm.decode(String.replace(out, "RECEIVE_FREQ_1", "RECEIVE_FREQ_2"))

    assert is_integer(line)

    assert {:error, %ParseError{reason: :invalid_value, line: 9}} =
             Tdm.decode(basic("", "TROPO_DRY = #{@t} -1"))

    assert {:error, %ParseError{reason: :invalid_value, line: 7}} =
             Tdm.decode(basic("DOPPLER_COUNT_BIAS = 0"))
  end

  test "XML collection dispatch, qualified elements, attributes and observation cardinality" do
    {:ok, m} = Tdm.decode(basic("", "ANGLE_1 = #{@t} 1\nRHUMIDITY = #{@t} 12"))
    {:ok, tdm} = Tdm.encode(m, format: :xml)
    [_, xml] = String.split(tdm, "?>", parts: 2)
    [_, omm] = String.split(read("g10.xml"), "?>", parts: 2)

    assert {:ok, %Orbital.Ccsds.Ndm{messages: [^m, %Ccsds.Omm{}, ^m]}} =
             Ccsds.decode_ndm("<ndm>" <> xml <> omm <> xml <> "</ndm>")

    assert {:ok, ^m} =
             Ccsds.decode(String.replace(xml, "<tdm ", "<tdm xmlns='urn:ccsds:schema:ndmxml' "))

    assert {:ok, ^m} =
             Tdm.decode(
               xml
               |> String.replace("<ANGLE_1>", "<ANGLE_1 units='deg'>")
               |> String.replace("<RHUMIDITY>", "<RHUMIDITY units='%'>")
             )

    for {target, replacement, reason} <- [
          {"<ANGLE_1>", "<ANGLE_1 units='rad'>", :invalid_unit},
          {"<EPOCH>", "<EPOCH units='s'>", :unexpected_attribute},
          {"<ANGLE_1>1.0</ANGLE_1>", "", :missing_observation},
          {"</ANGLE_1>", "</ANGLE_1><ANGLE_2>0</ANGLE_2>", :unexpected_block}
        ] do
      assert {:error, %ParseError{reason: ^reason, line: l}} =
               Tdm.decode(String.replace(xml, target, replacement))

      assert is_integer(l)
    end
  end

  test "constructed segment values obey reader rules and framing limits" do
    {:ok, msg} = Tdm.decode(basic())
    segment = hd(msg.segments)

    for {change, reason} <- [
          {%{segment | observations: []}, :missing_observation},
          {%{segment | observations: [{"INVALID", @t, 0}]}, :unknown_keyword},
          {%{segment | observations: [{"DOPPLER_COUNT", @t, 1.5}]}, :invalid_value},
          {%{segment | comments: %{data: ["first\nDATA_STOP"]}}, :invalid_value},
          {%{segment | comments: %{data: "comment"}}, :invalid_value},
          {%{
             segment
             | metadata: Map.put(segment.metadata, "TRACK_ID", String.duplicate("x", 255))
           }, :invalid_line}
        ] do
      assert {:error, %ParseError{reason: ^reason}} = Tdm.encode(%{msg | segments: [change]})
    end

    for newline <- ["\r", "\r\n", "\n\r"] do
      assert {:ok, ^msg} = Ccsds.decode(String.replace(basic(), "\n", newline))
    end

    assert {:error, %ParseError{line: 1, reason: :invalid_line}} =
             Tdm.decode(String.duplicate(" ", 255) <> "\n" <> basic())
  end

  test "Orekit independently reads version one writer output" do
    {:ok, msg} = Tdm.decode(read("tdm/e04.kvn"))

    for format <- [:kvn, :xml] do
      base = "orekit/encoded/tdm1.#{format}"
      assert {:ok, bytes} = Tdm.encode(msg, format: format, version: "1.0")
      assert bytes == read(base)
      [segment] = JSON.decode!(read(base <> ".json"))["segments"]
      assert segment["mode"] == "SEQUENTIAL"
      assert length(segment["observations"]) == length(hd(msg.segments).observations)
    end
  end

  test "both directions of the pinned Orekit exchange agree in SI" do
    for dir <- ["generated", "encoded"], ext <- ["xml", "kvn"] do
      base = "orekit/#{dir}/tdm.#{ext}"
      bytes = read(base)
      {:ok, m} = Tdm.decode(bytes)

      if dir == "encoded" do
        {:ok, source} = Tdm.decode(read("tdm/exchange.kvn"))
        assert {:ok, ^bytes} = Tdm.encode(source, format: String.to_existing_atom(ext))
      end

      segments = JSON.decode!(read(base <> ".json"))["segments"]
      assert length(segments) == length(m.segments)

      for {s, ref} <- Enum.zip(m.segments, segments) do
        assert s.metadata["MODE"] == ref["mode"]
        assert length(s.observations) == length(ref["observations"])

        for {{k, t, v}, [key, time, si]} <- Enum.zip(s.observations, ref["observations"]) do
          assert k == key
          assert {:ok, 0.0} == Epoch.elapsed(t, time, "UTC")
          value = if is_binary(v), do: String.to_float(v), else: v

          factor =
            cond do
              k in ~w(ANGLE_1 ANGLE_2) -> :math.pi() / 180
              k in ~w(DOPPLER_INTEGRATED DOPPLER_INSTANTANEOUS) -> 1000.0
              k == "STEC" -> 1.0e16
              k == "PRESSURE" -> 100.0
              k == "RHUMIDITY" -> 0.01
              true -> 1.0
            end

          assert_in_delta value * factor, si, max(1.0e-20, abs(si) * 4.5e-16)
        end
      end
    end
  end
end
