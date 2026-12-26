defmodule Orbital.OrbitData.OmmWriterTest do
  use ExUnit.Case, async: true
  alias Orbital.OrbitData.{Tle, Sgp4Elements, Sgp4XpElements, Catalog, EncodeError}
  alias Orbital.Ccsds.{Header, Omm, Ndm}

  @h %Header{
    creation_date: "2026-01-02T00:00:00Z",
    originator: "TEST & TEAM",
    comments: ["a < b"]
  }
  @e elem(Tle.decode(File.read!("test/fixtures/tle/vanguard.tle")), 1).elements
  @xp struct(Sgp4XpElements, Map.from_struct(@e))
      |> Map.merge(%{ephemeris_type: 4, bterm: 0.003456789012345, agom: 1.0e-5})

  defp roundtrip(e, h, format) do
    mod = e.__struct__
    assert {:ok, m} = mod.to_omm(e, header: h)
    assert {:ok, bytes} = Omm.encode(m, format: format)
    assert {:ok, decoded} = Omm.decode(bytes)
    assert decoded.header == h
    assert {:ok, ^e} = mod.from_omm(decoded)
    bytes
  end

  test "all corpus elements survive both wire encodings and editions" do
    for file <- ~w(active.tle vanguard.tle SGP4-VER.TLE),
        result <-
          Tle.decode_many(File.read!("test/fixtures/tle/" <> file),
            checksum: :record,
            trailing: :keep
          ),
        v <- ["2.0", "3.0"],
        format <- [:kvn, :xml] do
      {:ok, %{elements: e}} = result
      b = roundtrip(e, %{@h | version: v}, format)
      assert String.contains?(b, if(v == "2.0", do: "SGP/SGP4", else: "SGP4"))
      {:ok, m} = Omm.decode(b)
      {:ok, after_omm} = Sgp4Elements.from_omm(m)
      assert Tle.encode(after_omm) == Tle.encode(e)
    end
  end

  test "archived producer KVN retains the extra drag digits and projects onto the same TLE grid" do
    {:ok, source} =
      Omm.decode(File.read!("test/fixtures/tle/vanguard.kvn"), profile: :gp_producer)

    {:ok, e} = Sgp4Elements.from_omm(source)
    assert e.bstar != @e.bstar
    assert Tle.encode(e) == Tle.encode(@e)
    for format <- [:kvn, :xml], do: roundtrip(e, @h, format)
  end

  test "femtosecond epochs, seventeen digits, XP and UNKNOWN" do
    for format <- [:kvn, :xml], e <- [@e, @xp] do
      e = %{
        e
        | epoch: %{e.epoch | femtoseconds: 123_456_789_012_345},
          raan_deg: if(format == :xml, do: 1.2345678901234567, else: 1.234567890123456),
          object_name: "A < B & C",
          international_designator: nil,
          element_set_number: nil,
          revolution_number: nil
      }

      b = roundtrip(e, %{@h | message_id: "sample", classification: "PUBLIC"}, format)
      assert b =~ "UNKNOWN"
      assert b =~ ".123456789012345"
      assert b =~ "1.234567890123456"

      if is_struct(e, Sgp4XpElements) do
        assert b =~ "BTERM" and b =~ "AGOM"
        refute b =~ "BSTAR"

        assert {:error, _} =
                 Catalog.ingest([{"xp", b, %{format: :omm, namespace: "SATCAT"}}], source: "test")
      end
    end

    assert {:error, %{field: :ephemeris_type}} = Tle.encode(@xp)

    assert {:error, %{field: :version}} =
             Sgp4XpElements.to_omm(@xp, header: %{@h | version: "2.0"})

    for k <- [:bterm, :agom] do
      assert {:error, %{field: ^k}} =
               Sgp4XpElements.to_omm(Map.put(@xp, k, nil), header: @h, missing: :zero)
    end

    b = roundtrip(%{@e | object_name: nil, international_designator: nil}, @h, :kvn)

    assert {:ok, s} =
             Catalog.ingest([{"gp", b, %{format: :omm, namespace: "SATCAT"}}], source: "test")

    assert [%{aliases: [], orbit: {:sgp4, %{object_name: nil, international_designator: nil}}}] =
             Enum.to_list(s)

    refute inspect(s.report) =~ "non_designator_object_id"
  end

  test "half a decimal step is below 4.5 ulps in every binary64 decade" do
    for k <- -324..308 do
      # floor(log2(10^k)) using integer bit length. Negative powers of ten
      # are strictly between powers of two. Subnormals have fixed spacing.
      bits = byte_size(Integer.to_string(Integer.pow(10, abs(k)), 2))
      binade = if k < 0, do: -bits, else: bits - 1
      spacing = max(binade - 52, -1074)

      assert Integer.pow(10, max(k - 15, 0)) * Integer.pow(2, max(-spacing, 0)) <
               9 * Integer.pow(10, max(15 - k, 0)) * Integer.pow(2, max(spacing, 0))
    end
  end

  test "KVN mantissas keep at most sixteen digits while XML retains binary64" do
    errors =
      for x <- [
            1.2345678901234567,
            1.0000000000000004,
            1.0000000000000002,
            0.10000000000000005,
            1.7976931348623157e308
          ] do
        e = %{@e | bstar: x}
        roundtrip(e, @h, :xml)
        {:ok, m} = Sgp4Elements.to_omm(e, header: @h)
        {:ok, b} = Omm.encode(m)
        [_, mantissa] = Regex.run(~r/BSTAR = ([0-9.]+)/, b)
        assert byte_size(String.replace(mantissa, ".", "")) <= 16
        {:ok, m} = Omm.decode(b)
        {:ok, r} = Sgp4Elements.from_omm(m)
        <<i::64>> = <<x::float>>
        <<j::64>> = <<r.bstar::float>>
        abs(i - j)
      end

    assert Enum.max(errors) == 4
  end

  test "located input errors and explicit missing policy" do
    assert {:error, %{field: :header}} = Sgp4Elements.to_omm(@e)

    for {k, x} <- [
          creation_date: nil,
          creation_date: "bad",
          originator: nil,
          originator: " ",
          message_id: "a\nb",
          version: "1.0"
        ] do
      assert {:error, %EncodeError{field: ^k, keyword: keyword}} =
               Sgp4Elements.to_omm(@e, header: Map.put(@h, k, x))

      assert is_binary(keyword)
    end

    for {k, x} <- [
          object_name: "UNKNOWN",
          international_designator: "UNKNOWN",
          object_name: " bad",
          international_designator: "id\n",
          catalog_number: 1_000_000_000,
          ephemeris_type: 4,
          element_set_number: 10000,
          revolution_number: -1,
          frame: nil,
          epoch: %{@e.epoch | scale: :tai},
          bstar: nil,
          mean_motion_rev_per_day: 0,
          eccentricity: 1,
          inclination_deg: -1,
          raan_deg: 361,
          argument_of_perigee_deg: -2,
          mean_anomaly_deg: 361
        ] do
      assert {:error, %EncodeError{field: ^k, keyword: keyword}} =
               Sgp4Elements.to_omm(Map.put(@e, k, x), header: @h)

      assert is_binary(keyword)
    end

    for k <- [:element_set_number, :revolution_number] do
      assert {:error, %{field: ^k, reason: :missing}} =
               Sgp4Elements.to_omm(Map.put(@e, k, nil), header: %{@h | version: "2.0"})
    end

    for k <- [:mean_motion_dot_over_2, :mean_motion_ddot_over_6] do
      e = Map.put(@e, k, nil)
      assert {:error, %{field: ^k, reason: :missing}} = Sgp4Elements.to_omm(e, header: @h)
      assert {:ok, m} = Sgp4Elements.to_omm(e, header: @h, missing: :zero)
      assert {:ok, r} = Sgp4Elements.from_omm(m)
      assert Map.fetch!(r, k) == 0
    end
  end

  test "packed bytes match typed messages across chunks, versions and namespaces" do
    Code.require_file("../dev/tle_members.exs", __DIR__)

    for members <- [
          [
            {"active", File.read!("test/fixtures/tle/active.tle"),
             %{format: :tle, namespace: "SATCAT"}}
          ],
          apply(TleMembers, :members, [540])
        ] do
      {:ok, s} = Catalog.ingest(members, source: "test")
      elements = Enum.map(s, fn %{orbit: {:sgp4, e}} -> e end)
      assert {:ok, %{output: tle}} = Catalog.write_tle(s, [])
      assert IO.iodata_to_binary(tle) == Enum.map_join(elements, &elem(Tle.encode(&1), 1))

      for v <- ["2.0", "3.0"], f <- [:xml, :kvn] do
        h = %{@h | version: v}
        messages = Enum.map(elements, &elem(Sgp4Elements.to_omm(&1, header: h), 1))

        expected =
          if f == :xml,
            do: elem(Orbital.Ccsds.encode_ndm(%Ndm{messages: messages}), 1),
            else: Enum.map_join(messages, &elem(Omm.encode(&1), 1))

        assert {:ok, %{output: out, rows_written: n, skipped: []}} =
                 Catalog.write_omm(s, [], header: h, format: f)

        assert IO.iodata_to_binary(out) == expected
        assert {:ok, rows} = Omm.decode_all(expected)
        assert length(rows) == n
        assert Enum.all?(rows, &match?({:ok, _}, &1))
      end
    end
  end

  test "batch errors carry row and primary key, sparse overrides survive" do
    {:ok, s} = Catalog.bundled()
    assert {:error, %{row: 0, id: id}} = Catalog.write_tle(s, [])
    assert id == Catalog.entry(s, 0).id

    assert {:ok, %{skipped: [{_, _, %{reason: :unsupported_orbit}}]}} =
             Catalog.write_omm(s, [], header: @h, on_row_error: :skip)

    assert {:error, %{field: :message_id}} =
             Catalog.write_omm(s, [], header: %{@h | message_id: "repeated"})

    {:ok, s} =
      Catalog.ingest(
        [
          {"gp", File.read!("test/fixtures/tle/vanguard.tle"),
           %{format: :tle, namespace: "SATCAT"}}
        ],
        source: "test"
      )

    repack = fn e ->
      entry = %{Catalog.entry(s, 0) | orbit: {:sgp4, e}}
      store = Catalog.Store.append(%Catalog.Store{members: s.store.members}, entry, 0, 0)
      %{s | store: store}
    end

    e = %{@e | bstar: 1, mean_motion_dot_over_2: nil, object_name: "A & B"}
    with_missing = repack.(e)
    assert {:error, %{reason: :missing}} = Catalog.write_omm(with_missing, [], header: @h)

    for f <- [:kvn, :xml] do
      {:ok, m} = Sgp4Elements.to_omm(e, header: @h, missing: :zero)

      expected =
        if f == :kvn, do: Omm.encode(m), else: Orbital.Ccsds.encode_ndm(%Ndm{messages: [m]})

      assert {:ok, %{output: out}} =
               Catalog.write_omm(with_missing, [], header: @h, format: f, missing: :zero)

      assert {:ok, IO.iodata_to_binary(out)} == expected
    end

    for {k, x} <- [
          element_set_number: 4_294_967_296,
          bstar: Integer.pow(10, 400),
          mean_motion_dot_over_2: 9_007_199_254_740_993
        ] do
      wide = repack.(Map.put(@e, k, x))
      assert {:error, %{field: ^k, value: ^x}} = Catalog.write_omm(wide, [], header: @h)
      assert {:error, %{field: ^k, value: ^x}} = Catalog.write_tle(wide, [])

      assert {:error, %{reason: :empty_collection}} =
               Catalog.write_omm(wide, [], format: :xml, header: @h, on_row_error: :skip)
    end

    wide = repack.(%{@e | revolution_number: 4_294_967_296})
    assert {:ok, %{output: out}} = Catalog.write_omm(wide, [], header: @h)
    assert IO.iodata_to_binary(out) =~ "4294967296"
  end
end
