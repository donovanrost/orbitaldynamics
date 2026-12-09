defmodule Orbital.Ccsds.CodecTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds
  alias Orbital.Ccsds.{Epoch, Frame, Oem, Omm, Opm, ParseError}

  @fixtures Path.join(__DIR__, "fixtures")
  defp fixture(file), do: File.read!(Path.join(@fixtures, file))

  for filename <-
        ~w(g01.kvn g02.kvn g03.kvn g04.kvn g05.xml g07.kvn g08.kvn g09.kvn g10.xml g11.kvn g12.kvn g13.kvn g14.xml) do
    test "Annex G #{filename} round trips in both encodings" do
      {:ok, msg} = Ccsds.decode(fixture(unquote(filename)))

      for format <- [:kvn, :xml] do
        {:ok, bytes} = msg.__struct__.encode(msg, format: format)
        assert {:ok, ^msg} = Ccsds.decode(bytes)
      end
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
          assert length(seg.samples) == expected["first_segment_samples"]
          assert_in_delta elem(hd(seg.samples), 1) * 1000, expected["first_x_m"], 1.0e-8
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
    {:ok, rows} = Oem.states(msg, 1)
    assert length(rows) == 4
    {:ok, %{segments: [seg]}} = Oem.decode(fixture("g13.kvn"))
    assert [a, b] = seg.covariances
    assert tuple_size(a.values) == 21
    assert elem(a.values, 0) == 3.3313494e-4
    assert elem(b.values, 20) == 6.2244443e-10
  end

  test "NDM combined instantiation and strict catalogue header check" do
    assert {:ok, [%Omm{}, %Omm{}, %Omm{}]} = Ccsds.decode_ndm(fixture("g21.xml"))

    assert {:error, %ParseError{reason: :unsupported_message, keyword: "ocm", line: 1}} =
             Ccsds.decode_ndm("<ndm><ocm/></ndm>")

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

    assert {:error, :invalid_epoch} = Epoch.parts("2024-001T23:59:60", "UTC")
    assert {:ok, _} = Epoch.parts("002T12:00:00", "MET")
    assert {:error, {:unconvertible_time_system, "MET"}} = Epoch.to_epoch("002T12:00:00", "MET")
    assert {:ok, epoch} = Epoch.to_epoch("2000-001T12:00:00.0123", "TT")
    assert Epoch.format(epoch) == "2000-01-01T12:00:00.012300"
    assert Epoch.format(epoch, 4) == "2000-01-01T12:00:00.0123"
  end

  test "frame resolution respects center and convention" do
    assert {:ok, :earth_inertial_j2000} = Frame.resolve("EME2000", "EARTH")
    assert {:error, :unresolved_frame} = Frame.resolve("EME2000", "MARS")
    assert {:error, :ambiguous_frame} = Frame.resolve("TOD", "EARTH")
    assert {:ok, :tod} = Frame.resolve("TOD", "EARTH", convention: :iau_2006_2000a)
  end
end
