defmodule Orbital.Ccsds.ValidationTest do
  use ExUnit.Case, async: false
  alias Orbital.Ccsds.{Oem, Omm, Opm, ParseError}
  defp read(file), do: File.read!(Path.join([__DIR__, "fixtures", file]))

  test "both encodings preserve version 2 and reject newer fields on downgrade" do
    for {file, module} <- [{"g01.kvn", Opm}, {"g09.kvn", Omm}, {"g11.kvn", Oem}],
        format <- [:kvn, :xml] do
      {:ok, message} = module.decode(read(file))
      {:ok, bytes} = module.encode(message, version: "2.0", format: format)
      assert {:ok, %{header: %{version: "2.0"}}} = module.decode(bytes)
      newer = put_in(message.header.message_id, "EXAMPLE")

      assert {:error, %ParseError{reason: :unsupported_version, keyword: "MESSAGE_ID"}} =
               module.encode(newer, version: "2.0", format: format)
    end
  end

  test "SGP4-XP coefficients survive interchange" do
    input =
      read("g09.kvn")
      |> String.replace("SGP/SGP4", "SGP4-XP")
      |> String.replace("BSTAR", "BTERM")
      |> String.replace("[1/ER]", "[m**2/kg]")
      |> String.replace("MEAN_MOTION_DDOT", "AGOM")
      |> String.replace("[rev/day**3]", "[m**2/kg]")

    assert {:ok, msg} = Omm.decode(input)
    assert hd(msg.segments).blocks.tle["BTERM"] == 0.0001
    assert {:ok, xml} = Omm.encode(msg, format: :xml)
    assert {:ok, ^msg} = Omm.decode(xml)
    assert {:error, %ParseError{reason: :unsupported_version}} = Omm.encode(msg, version: "2.0")
  end

  test "mixed acceleration rows retain their shape" do
    {:ok, msg} = Oem.decode(read("g12.kvn"))
    [seg] = msg.segments
    [first | rest] = Enum.to_list(seg.states)
    shorter = first |> Tuple.to_list() |> Enum.take(7) |> List.to_tuple()

    mixed = %{
      msg
      | segments: [
          Oem.Segment.new!(seg.metadata, [shorter | rest], seg.covariances, seg.comments)
        ]
    }

    for f <- [:kvn, :xml] do
      {:ok, bytes} = Oem.encode(mixed, format: f)
      assert {:ok, ^mixed} = Oem.decode(bytes)
    end
  end

  test "covariance order and consecutive segment coverage" do
    input = read("g13.kvn") |> String.replace("2019-12-29T21:00:00", "2019-12-28T21:29:07.267")
    assert {:error, %ParseError{reason: :epoch_order}} = Oem.decode(input)
    input = read("g11.kvn") |> String.replace("2019-12-28T22:08:02.5", "2019-12-28T20:00:00")
    assert {:error, %ParseError{reason: :epoch_order}} = Oem.decode(input)
  end

  test "DTD declarations and foreign attribute names are rejected" do
    message = read("g05.xml")

    assert {:error, %ParseError{reason: :invalid_xml}} =
             Opm.decode(
               String.replace(
                 message,
                 "<opm ",
                 "<!DOCTYPE opm [<!ENTITY sample 'example'>]><opm "
               )
             )

    assert {:error, %ParseError{reason: :unexpected_attribute}} =
             Opm.decode(String.replace(message, "<header>", "<header other='unused'>"))

    assert {:error, %ParseError{reason: :unexpected_text}} =
             Opm.decode(String.replace(message, "<header>", "<header>wrong level"))
  end

  test "foreign XML names never become VM atoms" do
    for i <- 1..10_000 do
      name = "ccsds_unknown_element_#{i}"

      assert {:error, %ParseError{reason: :unsupported_message}} =
               Orbital.Ccsds.decode("<#{name}/>")

      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    end
  end

  test "sixteen digit precision retains small covariances and finite extrema" do
    for number <- [
          1.0000000000000004,
          1.0000000000000016,
          2.33e-170,
          1.7976931348623157e308,
          5.0e-324
        ] do
      text = Orbital.Ccsds.Number.format(number)
      result = Orbital.Ccsds.Number.read(text, 1, "CX_X")
      assert abs(number - result) <= 5.0e-16 * abs(number) + 5.0e-324
    end
  end
end
