defmodule Orbital.OrbitData.TleTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.Omm
  alias Orbital.Foundation.Frame
  alias Orbital.OrbitData.{Sgp4Elements, Tle}
  @fixtures Path.expand("../../fixtures/tle", __DIR__)
  @first "1 00005U 58002B   00179.78495062  .00000023  00000-0  28098-4 0  4753"
  @second "2 00005  34.2682 348.7242 1859667 331.7664  19.3264 10.82419157413667"

  defp fixture(name), do: File.read!(Path.join(@fixtures, name))

  defp replace(line, pos, value) do
    <<head::binary-size(^pos - 1), _::binary-size(byte_size(^value)), rest::binary>> = line
    head <> value <> rest
  end

  test "Vallado inputs match the independent C++ decoder at the published precision" do
    results = Tle.decode_many(fixture("SGP4-VER.TLE"), checksum: :record, trailing: :keep)
    expected = :json.decode(fixture("vallado.json"), :ok, %{null: nil}) |> elem(0)
    assert length(results) == length(expected)
    assert length(results) == 33
    assert Enum.all?(results, &match?({:ok, _}, &1))

    for {{:ok, r}, row} <- Enum.zip(results, expected) do
      {sec, fields} = Map.pop!(row, "seconds_since_j2000")

      for {key, value} <- fields,
          do: assert(Map.fetch!(r.elements, String.to_existing_atom(key)) == value)

      assert_in_delta Orbital.Foundation.Epoch.to_seconds(r.elements.epoch), sec, 1.0e-6
      assert r.elements.frame == Frame.teme()
      {nil, tail} = r.trailing
      assert tail == binary_part(r.line2, 69, byte_size(r.line2) - 69)
      assert length(String.split(tail)) == 3
    end

    faults =
      for {:ok, r} <- results,
          {:checksum_mismatch, n, _, _} <- r.diagnostics,
          do: {r.elements.catalog_number, n}

    assert Enum.map(faults, &elem(&1, 0)) == [33333, 33333, 33334, 33335, 33335]
    strict = Tle.decode_many(fixture("SGP4-VER.TLE"), trailing: :keep)

    assert for({:error, e} <- strict, do: {e.line, e.columns, e.reason}) ==
             faults
             |> Enum.uniq_by(&elem(&1, 0))
             |> Enum.map(fn {_, n} -> {n, 69..69, :checksum_mismatch} end)
  end

  test "day zero, leap years and last tick recover exact calendar microseconds" do
    for {token, iso} <- [
          {"57000.00000000", "1956-12-31T00:00:00.000000Z"},
          {"56366.99999999", "2056-12-31T23:59:59.999136Z"},
          {"98  1.12345678", "1998-01-01T02:57:46.665792Z"}
        ] do
      line = replace(@first, 19, token)
      assert {:ok, r} = Tle.decode([line, @second], checksum: :record)
      assert Orbital.Ccsds.Epoch.format(r.elements.epoch) == iso
      {:ok, dt, 0} = DateTime.from_iso8601(iso)

      assert round(Orbital.Foundation.Epoch.to_seconds(r.elements.epoch) * 1_000_000) ==
               DateTime.diff(dt, ~U[2000-01-01 12:00:00Z], :microsecond)
    end

    assert {:ok, metadata} = Orbital.OrbitData.inspect_tle([@first, @second])
    assert metadata["epoch"]["iso8601"] == "2000-06-27T18:50:19.733568Z"
  end

  test "Alpha-5 boundaries, optional and padded fields" do
    for {token, number} <- [
          {"A0000", 100_000},
          {"H9999", 179_999},
          {"J0000", 180_000},
          {"P0000", 230_000},
          {"Z9999", 339_999},
          {"    5", 5}
        ] do
      first =
        @first
        |> replace(3, token)
        |> replace(10, "58  2  B")
        |> replace(45, "        ")
        |> replace(54, "        ")
        |> replace(63, "      ")

      {:ok, r} = Tle.decode([first, replace(@second, 3, token)], checksum: :record)
      assert r.elements.catalog_number == number
      assert r.elements.international_designator == "1958-002B"

      assert {r.elements.bstar, r.elements.mean_motion_ddot_over_6, r.elements.ephemeris_type,
              r.elements.element_set_number} == {0.0, 0.0, 0, nil}
    end

    # A replaces a leading zero, so both checksums remain valid.
    assert {:ok, _} = Tle.decode([replace(@first, 3, "A0005"), replace(@second, 3, "A0005")])
  end

  test "space padding retains the implied decimal place and numeric catalog identity" do
    first = @first |> replace(45, "- 1234-5") |> replace(54, "  1234+2")
    second = @second |> replace(3, "    5") |> replace(27, "   1765")
    assert {:ok, %{elements: e}} = Tle.decode([first, second], checksum: :record)

    assert {e.catalog_number, e.eccentricity, e.mean_motion_ddot_over_6, e.bstar} ==
             {5, 0.0001765, -0.0000001234, 1.234}

    assert {:error, %{line: 2, columns: 3..7, reason: :expected_digits}} =
             Tle.decode([first, replace(second, 3, "I0000")], checksum: :record)

    assert {:error, %{line: 2, field: :eccentricity, reason: :expected_digits}} =
             Tle.decode([first, replace(second, 27, "       ")], checksum: :record)
  end

  test "invalid fields report physical positions, including skipped lines" do
    for {which, pos, bad, cols, key, reason} <- [
          {1, 2, "X", 2..2, :separator, :expected_space},
          {2, 2, "X", 2..2, :separator, :expected_space},
          {1, 9, "X", 9..9, :separator, :expected_space},
          {1, 8, "X", 8..8, :classification, :invalid_value},
          {1, 19, "x0", 19..20, :epoch_year, :expected_digits},
          {1, 19, "00367", 21..23, :epoch_day, :out_of_range},
          {1, 19, "01366", 21..23, :epoch_day, :out_of_range},
          {1, 15, "   ", 15..17, :international_designator, :invalid_piece},
          {1, 34, "XX", 34..43, :mean_motion_dot_over_2, :invalid_decimal},
          {1, 45, " 12345*6", 45..52, :mean_motion_ddot_over_6, :invalid_exponential},
          {1, 54, " 12X45-6", 54..61, :bstar, :expected_digits},
          {1, 63, "3", 63..63, :ephemeris_type, :unsupported_ephemeris_type},
          {1, 63, "4", 63..63, :ephemeris_type, :unsupported_ephemeris_type},
          {1, 65, " +12", 65..68, :element_set_number, :expected_digits},
          {2, 9, "181.0000", 9..16, :inclination_deg, :out_of_range},
          {2, 18, "361.0000", 18..25, :raan_deg, :out_of_range},
          {2, 27, "X", 27..33, :eccentricity, :expected_digits},
          {2, 35, "abc", 35..42, :argument_of_perigee_deg, :expected_digits},
          {2, 44, "361", 44..51, :mean_anomaly_deg, :out_of_range},
          {2, 53, "00.00000000", 53..63, :mean_motion_rev_per_day, :out_of_range},
          {2, 64, "X", 64..68, :revolution_number, :expected_digits},
          {2, 3, "00006", 3..7, :catalog_number, :mismatch}
        ] do
      lines = List.update_at([@first, @second], which - 1, &replace(&1, pos, bad))
      assert {:error, e} = Tle.decode(["# comment", "" | lines], checksum: :record)
      assert {e.line, e.columns, e.field, e.reason} == {which + 2, cols, key, reason}
    end

    for bad <- ["I0000", "O0000", "a0000", "A1X34"] do
      assert {:error, %{columns: 3..7, field: :catalog_number, line: 1}} =
               Tle.decode([replace(@first, 3, bad), replace(@second, 3, bad)], checksum: :record)
    end
  end

  test "recorded exceptions are local, optional suffixes and checksum columns are distinct" do
    short = binary_part(@first, 0, 68)
    assert {:error, %{columns: 69..69, reason: :missing_checksum}} = Tle.decode([short, @second])

    assert {:ok, %{diagnostics: [{:missing_checksum, 1}]}} =
             Tle.decode([short, @second], checksum: :record)

    assert {:error, %{reason: :short_line}} =
             Tle.decode([binary_part(short, 0, 67), @second], checksum: :record)

    assert {:error, %{reason: :invalid_digit}} =
             Tle.decode([short <> "?", @second], checksum: :record)

    assert {:error, %{reason: :unexpected_text, line: 2}} =
             Tle.decode([@first, @second <> " 0 10 1"])
  end

  test "stream recovers after malformed and incomplete records, and stops on demand" do
    lines = [
      "\uFEFF# source\r\n",
      "",
      "0 FIRST   \r\n",
      @first,
      @second,
      @first,
      replace(@second, 69, "0"),
      @first,
      @first,
      @second,
      "LAST",
      @first,
      @second
    ]

    assert [{:ok, a}, {:error, b}, {:error, c}, {:ok, d}, {:ok, e}] = Tle.decode_many(lines)
    assert {a.elements.object_name, a.line_numbers} == {"FIRST", {4, 5}}
    assert {b.line, b.reason, c.line, c.reason} == {7, :checksum_mismatch, 8, :missing_line}
    assert {d.elements.object_name, e.elements.object_name} == {nil, "LAST"}

    source =
      Stream.concat(
        [@first, @second],
        Stream.repeatedly(fn -> flunk("read beyond requested record") end)
      )

    assert [{:ok, _}] = source |> Tle.stream() |> Enum.take(1)
  end

  defp producer_message do
    # CelesTrak leaves both mandatory CCSDS header values empty.
    fixture("vanguard.kvn")
    |> String.replace("= .", "= 0.")
    |> String.replace(~r/(CREATION_DATE\s*=)[ \t]*\r?\n/, "\\1 2026-12-09T00:00:00Z\n")
    |> String.replace(~r/(ORIGINATOR\s*=)[ \t]*\r?\n/, "\\1 TEST\n")
  end

  test "CelesTrak OMM and TLE agree on every element to TLE precision" do
    {:ok, record} = Tle.decode(fixture("vanguard.tle"))
    {:ok, message} = Omm.decode(producer_message())
    {:ok, omm} = Sgp4Elements.from_omm(message)

    for {fmt, bytes, elements} <- [
          {:tle, fixture("vanguard.tle"), record.elements},
          {:omm, producer_message(), omm}
        ] do
      member = {"vanguard", bytes, %{format: fmt, namespace: "SATCAT"}}
      assert {:ok, snapshot} = Orbital.OrbitData.Catalog.ingest([member], source: "fixture")
      assert {:ok, entry} = Orbital.OrbitData.Catalog.fetch(snapshot, {"SATCAT", 5})
      assert entry.orbit == {:sgp4, elements}
      assert [^entry] = Orbital.OrbitData.Catalog.by_alias(snapshot, {"COSPAR", "1958-002B"})
    end

    assert omm.bstar == 0.00031959263
    assert record.elements == %{omm | bstar: Float.round(omm.bstar, 8)}

    {:ok, representable} =
      producer_message() |> String.replace(".31959263E-3", ".31959E-3") |> Omm.decode()

    assert Sgp4Elements.from_omm(representable) == {:ok, record.elements}
    {:ok, xml} = Omm.encode(message, format: :xml)
    assert {:ok, decoded} = Omm.decode(xml)
    assert Sgp4Elements.from_omm(decoded) == {:ok, omm}
  end

  test "OMM conversion rejects incompatible metadata and preserves nine-digit catalog IDs" do
    {:ok, %{segments: [seg]} = msg} = Omm.decode(producer_message())

    for {key, value} <-
          [
            {"TIME_SYSTEM", "TAI"},
            {"REF_FRAME", "GCRF"},
            {"CENTER_NAME", "MARS"},
            {"REF_FRAME_EPOCH", "2000-01-01T12:00:00"}
          ] ++
            Enum.map(~w(SGP SGP4-XP PPT3 DSST USM), &{"MEAN_ELEMENT_THEORY", &1}) do
      changed = %{seg | metadata: Map.put(seg.metadata, key, value)}

      assert {:error, {:invalid_field, ^key}} =
               Sgp4Elements.from_omm(%{msg | segments: [changed]})
    end

    sma =
      update_in(
        seg.blocks[:mean],
        &(&1 |> Map.delete("MEAN_MOTION") |> Map.put("SEMI_MAJOR_AXIS", 7000))
      )

    assert {:error, {:invalid_field, "MEAN_MOTION"}} =
             Sgp4Elements.from_omm(%{msg | segments: [sma]})

    xp = put_in(seg.blocks[:tle]["EPHEMERIS_TYPE"], 4)

    assert {:error, {:invalid_field, "EPHEMERIS_TYPE"}} =
             Sgp4Elements.from_omm(%{msg | segments: [xp]})

    optional =
      update_in(
        seg.blocks[:tle],
        &Map.drop(
          &1,
          ~w(CLASSIFICATION_TYPE EPHEMERIS_TYPE ELEMENT_SET_NO REV_AT_EPOCH MEAN_MOTION_DOT MEAN_MOTION_DDOT)
        )
      )

    assert {:ok,
            %{
              classification: "U",
              ephemeris_type: 0,
              element_set_number: nil,
              revolution_number: nil,
              mean_motion_dot_over_2: nil,
              mean_motion_ddot_over_6: nil
            }} =
             Sgp4Elements.from_omm(%{msg | segments: [optional]})

    large = put_in(seg.blocks[:tle]["NORAD_CAT_ID"], 999_999_999)

    assert {:ok, %{catalog_number: 999_999_999}} =
             Sgp4Elements.from_omm(%{msg | segments: [seg, large]}, 1)

    assert {:error, :missing_segment} = Sgp4Elements.from_omm(msg, 1)
  end
end
