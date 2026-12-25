defmodule Orbital.Ccsds.CodecTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds
  alias Orbital.Ccsds.{Epoch, Frame, Oem, Omm, Opm, ParseError}

  @fixtures Path.join(__DIR__, "fixtures")
  defp fixture(file), do: File.read!(Path.join(@fixtures, file))

  for filename <-
        ~w(g01.kvn g02.kvn g03.kvn g04.kvn g05.xml g07.kvn g08.kvn g09.kvn g10.xml g11.kvn g12.kvn g13.kvn) do
    test "Annex G #{filename} round trips in both encodings" do
      {:ok, msg} = Ccsds.decode(fixture(unquote(filename)))

      for format <- [:kvn, :xml] do
        {:ok, bytes} = msg.__struct__.encode(msg, format: format)
        assert {:ok, ^msg} = Ccsds.decode(bytes)
      end
    end
  end

  test "Annex G-14 covariance follows the declared stop by one hour" do
    bytes = fixture("g14.xml")
    assert {:error, %ParseError{reason: :epoch_out_of_span, line: line}} = Oem.decode(bytes)
    assert line > 0
    extended = String.replace(bytes, "<STOP_TIME>2019-12-28T21", "<STOP_TIME>2019-12-28T22")
    assert {:ok, msg} = Oem.decode(extended)

    for format <- [:kvn, :xml] do
      assert {:ok, encoded} = Oem.encode(msg, format: format)
      assert {:ok, ^msg} = Oem.decode(encoded)
    end
  end

  test "shared, independently generated physical values and structure" do
    for name <- ~w(g02 g04 g09 g11 g12 g13 physical), ext <- ~w(xml kvn) do
      {:ok, msg} = Ccsds.decode(fixture("orekit/generated/#{name}.#{ext}"))
      expected = :json.decode(fixture("orekit/generated/#{name}.json"))
      seg = hd(msg.segments)

      case msg do
        %Opm{} ->
          assert_in_delta seg.blocks.state["X"] * 1000, expected["x_m"], 1.0e-8
          assert length(seg.maneuvers) == expected["maneuvers"]

        %Omm{} ->
          assert seg.blocks.mean["ECCENTRICITY"] == expected["eccentricity"]

          assert_in_delta seg.blocks.mean["INCLINATION"] * :math.pi() / 180,
                          expected["inclination_rad"],
                          1.0e-16

        %Oem{} ->
          assert length(msg.segments) == expected["segments"]
          assert Enum.count(seg.states) == expected["first_segment_samples"]
          assert_in_delta elem(Enum.at(seg.states, 0), 1) * 1000, expected["first_x_m"], 1.0e-8
      end
    end
  end

  test "Orekit reads the current Elixir writer outputs in both formats" do
    for name <- ~w(g02 g09 g13), format <- [:xml, :kvn] do
      {:ok, msg} = Ccsds.decode(fixture("orekit/generated/#{name}.kvn"))
      assert {:ok, bytes} = msg.__struct__.encode(msg, format: format)
      assert bytes == fixture("orekit/encoded/#{name}.#{format}")

      assert fixture("orekit/encoded/#{name}.#{format}.json") ==
               fixture("orekit/generated/#{name}.json")
    end
  end

  test "multi-segment ephemeris and packed covariance" do
    {:ok, msg} = Oem.decode(fixture("g11.kvn"))
    assert Enum.count(Enum.at(msg.segments, 1).states) == 4
    {:ok, %{segments: [seg]}} = Oem.decode(fixture("g13.kvn"))
    assert [a, b] = Enum.to_list(seg.covariances)
    assert tuple_size(a.values) == 21
    assert elem(a.values, 0) == 3.3313494e-4
    assert elem(b.values, 20) == 6.2244443e-10
  end

  test "NDM combined instantiation and strict catalogue header check" do
    assert {:ok, %Orbital.Ccsds.Ndm{messages: [%Omm{}, %Omm{}, %Omm{}]}} =
             Ccsds.decode_ndm(fixture("g21.xml"))

    assert {:error, %ParseError{reason: :unsupported_message, keyword: "unknown", line: 1}} =
             Ccsds.decode_ndm("<ndm><unknown/></ndm>")

    assert {:error, %ParseError{reason: :empty_value, keyword: "CREATION_DATE"}} =
             Ccsds.decode_ndm(fixture("catalogue.xml"))
  end

  test "KVN syntax, epochs and structure report the source location" do
    for {old, new, reason} <- [
          {"OBJECT_NAME", "ALIEN", :unknown_keyword},
          {"OBJECT_NAME", "OBJECT_ID = DUP\nOBJECT_NAME", :duplicate_keyword},
          {"6503.514000", ".5", :invalid_number},
          {"6503.514000", "1.0 [m]", :invalid_unit},
          {"2022-12-18T14:28:15.1172", "2022-366T14:28:15", :invalid_epoch},
          {"2022-12-18T14:28:15.1172", "2022-353T14:28:61", :invalid_epoch}
        ] do
      assert {:error, %ParseError{reason: ^reason, line: line}} =
               fixture("g01.kvn") |> String.replace(old, new) |> Ccsds.decode()

      assert line > 0
    end

    assert {:error, %ParseError{reason: :unsupported_version}} =
             Opm.decode(String.replace(fixture("g01.kvn"), "3.0\n", "1.0\n", global: false))
  end

  test "mandatory fields, conditional elements and OEM coverage report source locations" do
    remove = fn data, key -> Regex.replace(~r/^#{key}\s*=.*$\n?/m, data, "") end
    opm = fixture("g04.kvn")
    omm = fixture("g09.kvn")
    oem = fixture("g13.kvn")
    [_, segment] = String.split(oem, "META_START", parts: 2)
    xp = String.replace(omm, "SGP/SGP4", "SGP4-XP")

    for {bytes, reason} <- [
          {remove.(opm, "ORIGINATOR"), :missing_keyword},
          {remove.(opm, "OBJECT_ID"), :missing_keyword},
          {remove.(opm, "CZ_DOT_Z_DOT"), :missing_keyword},
          {String.replace(omm, "BSTAR ", "BTERM = 1.0\nBSTAR "), :invalid_combination},
          {String.replace(xp, "BSTAR ", "BTERM = 1.0\nAGOM = 0.2\nBSTAR "), :invalid_combination},
          {String.replace(omm, "MEAN_MOTION ", "SEMI_MAJOR_AXIS = 6500\nMEAN_MOTION "),
           :invalid_combination},
          {remove.(omm, "MEAN_MOTION"), :invalid_combination},
          {String.replace(opm, "TRUE_ANOMALY ", "MEAN_ANOMALY = 20.0\nTRUE_ANOMALY "),
           :invalid_combination},
          {remove.(fixture("g02.kvn"), "MASS"), :invalid_combination},
          {oem <> "\nMETA_START" <> String.replace(segment, "UTC", "TAI"), :time_system_mismatch},
          {String.replace(oem, ~r/^2019-12-28/m, "2019-12-27", global: false),
           :epoch_out_of_span},
          {String.replace(oem, "EPOCH = 2019-12-29", "EPOCH = 2019-12-31"), :epoch_out_of_span},
          {String.replace(oem, "22:08:02.5", "20:08:02.5"), :epoch_order},
          {String.replace(oem, "01:18:02.5", "02:18:02.5"), :epoch_order}
        ] do
      assert {:error, %ParseError{reason: ^reason, line: line}} = Ccsds.decode(bytes)
      assert is_integer(line) and line > 0
    end
  end

  test "bracketed free text and user-defined parameter names" do
    bytes = String.replace(fixture("g09.kvn"), "GOES 9", "GOES 9 [A]")
    assert {:ok, msg} = Omm.decode(bytes)
    assert [seg] = msg.segments
    assert seg.metadata["OBJECT_NAME"] == "GOES 9 [A]"

    assert {:error, %ParseError{reason: :invalid_value}} =
             Omm.decode(String.replace(bytes, "EARTH_MODEL", "EARTH MODEL"))

    for name <- ["", "A B", "A=B"], format <- [:kvn, :xml] do
      assert {:error, %ParseError{reason: :invalid_value}} =
               Omm.encode(%{msg | segments: [%{seg | user_defined: [{name, "value"}]}]},
                 format: format
               )
    end
  end

  test "decoders return structured results for truncated and altered fixture bytes" do
    :rand.seed(:exsss, {318, 270, 139})

    for file <- ~w(g04.kvn g05.xml g09.kvn g10.xml g12.kvn g14.xml g21.xml) do
      data = fixture(file)
      size = byte_size(data)
      decode = if file == "g21.xml", do: &Ccsds.decode_ndm/1, else: &Ccsds.decode/1
      truncated = for n <- 0..size//max(1, div(size, 45)), do: binary_part(data, 0, n)

      altered =
        for _ <- 1..64 do
          n = :rand.uniform(size) - 1
          <<head::binary-size(^n), _, tail::binary>> = data
          head <> <<:rand.uniform(256) - 1>> <> tail
        end

      for bytes <- truncated ++ altered do
        result = decode.(bytes)
        assert match?({:ok, _}, result) or match?({:error, %ParseError{}}, result)
      end
    end
  end

  test "XML rejects document types and unexpected structure" do
    assert {:error, %ParseError{reason: :invalid_xml}} = Ccsds.decode("<!DOCTYPE opm><opm/>")

    assert {:error, %ParseError{reason: :unexpected_namespace}} =
             Ccsds.decode("<opm xmlns='urn:invalid'/>")

    assert {:error, %ParseError{reason: :unexpected_block}} =
             Ccsds.decode(String.replace(fixture("g05.xml"), "<header>", "<body>"))
  end

  test "UTC leap seconds, ordinal epochs and fine relative precision" do
    assert {:ok, 2.0} = Epoch.elapsed("2017-001T00:00:00Z", "2016-366T23:59:59Z", "UTC")
    assert {:ok, 1.0} = Epoch.elapsed("2017-001T00:00:00Z", "2016-366T23:59:60Z", "UTC")

    assert {:ok, 1.0e-18} =
             Epoch.elapsed(
               "2024-001T00:00:00.999999999999999999",
               "2024-001T00:00:00.999999999999999998",
               "TAI"
             )

    assert {:ok, 1.0e-18} =
             Epoch.elapsed("2024-001T00:00:01", "2024-001T00:00:00.999999999999999999", "UTC")

    assert {:error, :invalid_epoch} = Epoch.parts("2024-001T23:59:60", "UTC")
    assert {:ok, _} = Epoch.parts("002T12:00:00", "MET")
    assert {:error, {:unconvertible_time_system, "MET"}} = Epoch.to_epoch("002T12:00:00", "MET")
    assert {:ok, epoch} = Epoch.to_epoch("2000-001T12:00:00.0123", "TT")
    assert Epoch.format(epoch) == "2000-01-01T12:00:00.012300"
    assert Epoch.format(epoch, 4) == "2000-01-01T12:00:00.0123"
  end

  test "Earth OPM and OEM preserve SANA labels through KVN and XML" do
    for file <- ~w(g01.kvn g11.kvn), label <- ~w(MOD TOD TDR), format <- [:kvn, :xml] do
      bytes =
        fixture(file)
        |> String.replace("MARS BARYCENTER", "EARTH")
        |> String.replace(["ITRF2000", "EME2000"], label)

      {:ok, msg} = Ccsds.decode(bytes)
      {:ok, encoded} = msg.__struct__.encode(msg, format: format)
      assert {:ok, ^msg} = Ccsds.decode(encoded)

      for seg <- msg.segments do
        assert seg.metadata["REF_FRAME"] == label
        assert {:ok, axes} = Frame.resolve(label, seg.metadata["CENTER_NAME"])
        assert {:ok, ^label} = Frame.earth_label(axes)
      end
    end

    for {label, axes} <- [
          {"MOD", Orbital.Foundation.Frame.mod()},
          {"TOD", Orbital.Foundation.Frame.tod()}
        ] do
      assert {:ok, ^label} = Frame.earth_label(axes, convention: :iau_2006_2000a)
      assert {:ok, ^axes} = Frame.resolve(label, "EARTH", convention: :iau_2006_2000a)
      assert {:error, _} = Frame.earth_label(axes)
    end
  end

  test "frame resolution respects center and convention" do
    assert {:ok, %Orbital.Foundation.Frame{name: :eci_j2000}} = Frame.resolve("EME2000", "EARTH")
    assert {:error, :unresolved_frame} = Frame.resolve("EME2000", "MARS")

    for {labels, expected} <- [
          {~w(MOD MOD_EARTH), Orbital.Foundation.Frame.mod_fk5()},
          {~w(TOD TOD_EARTH), Orbital.Foundation.Frame.tod_fk5()},
          {~w(TDR GTOD GRC), Orbital.Foundation.Frame.gtod_fk5()}
        ] do
      for label <- labels, do: assert({:ok, ^expected} = Frame.resolve(label, "EARTH"))
      assert {:ok, label} = Frame.earth_label(expected)
      assert label == hd(labels)
      assert {:ok, ^expected} = Frame.resolve(label, "EARTH", convention: :iau_1976_1980)
    end

    assert {:ok, %Orbital.Foundation.Frame{} = tod} =
             Frame.resolve("TOD", "EARTH", convention: :iau_2006_2000a)

    assert tod == Orbital.Foundation.Frame.tod()
  end

  test "Moon ICRF TDB messages preserve the declared centre and scale" do
    for {file, codec} <- [{"g13.kvn", Oem}, {"g01.kvn", Opm}] do
      {:ok, msg} = codec.decode(fixture(file))
      [s] = msg.segments
      m = %{s.metadata | "CENTER_NAME" => "MOON", "REF_FRAME" => "ICRF", "TIME_SYSTEM" => "TDB"}

      segment =
        case codec do
          Oem -> Oem.Segment.new!(m, s.states, s.covariances, s.comments)
          Opm -> %{s | metadata: m}
        end

      lunar = %{msg | segments: [segment]}

      for format <- [:kvn, :xml] do
        assert {:ok, bytes} = codec.encode(lunar, format: format)
        assert {:ok, ^lunar} = codec.decode(bytes)
      end
    end

    for {label, f} <- [
          {"ICRF", :moon_icrf},
          {"EME2000", :moon_eme2000},
          {"MOON_ME", :moon_me},
          {"MOON_PA440", :moon_pa}
        ] do
      assert Frame.resolve(label, "MOON") == {:ok, apply(Orbital.Foundation.Frame, f, [])}
    end

    # The IAU-node-of-epoch frame is quasi-inertial.
    assert {:error, :unresolved_frame} = Frame.resolve("MOON_MEIAUE", "MOON")
    assert {:error, :unresolved_frame} = Frame.resolve("MOON_PA421", "MOON")
  end
end
