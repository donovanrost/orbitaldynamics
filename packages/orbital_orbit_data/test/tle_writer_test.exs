defmodule Orbital.OrbitData.TleWriterTest do
  use ExUnit.Case, async: true
  alias Orbital.OrbitData.{Tle, EncodeError}
  alias Orbital.Foundation.Epoch
  @source File.read!("test/fixtures/tle/vanguard.tle") |> String.replace("\r", "")
  @e elem(Tle.decode(@source), 1).elements

  test "independent canonical pairs and verification normalizations" do
    bytes = File.read!("test/fixtures/tle/active.tle")
    records = Tle.decode_many(bytes)
    assert length(records) == 36

    assert IO.iodata_to_binary(for {:ok, r} <- records, do: elem(Tle.encode(r.elements), 1)) ==
             bytes

    assert {:ok, @source} = Tle.encode(@e, name_width: 24)

    records =
      Tle.decode_many(File.read!("test/fixtures/tle/SGP4-VER.TLE"),
        checksum: :record,
        trailing: :keep
      )

    assert length(records) == 33

    Enum.each(records, fn {:ok, r} ->
      assert {:ok, b} = Tle.encode(r.elements)
      assert {:ok, t} = Tle.decode(b, checksum: :verify)
      assert t.elements === r.elements

      <<a::binary-size(50), x::binary-size(2), b::binary-size(7), y::binary-size(2), 32, z,
        c::binary-size(5), _>> = r.line1

      normalize = fn exp -> if exp == "-0", do: "+0", else: exp end

      assert binary_part(t.line1, 0, 68) ==
               a <>
                 normalize.(x) <>
                 b <> normalize.(y) <> " " <> <<if(z == 32, do: ?0, else: z)>> <> c

      assert binary_part(t.line2, 0, 68) == binary_part(r.line2, 0, 68)
    end)
  end

  test "limits, policies and name disambiguation" do
    for {n, token} <- [
          {99999, "99999"},
          {100_000, "A0000"},
          {180_000, "J0000"},
          {230_000, "P0000"},
          {339_999, "Z9999"}
        ] do
      e = %{
        @e
        | catalog_number: n,
          revolution_number: 99999,
          element_set_number: nil,
          international_designator: nil
      }

      assert {:ok, b} = Tle.encode(e, catalog_number: :alpha5)
      assert String.contains?(b, "1 " <> token)
      assert {:ok, %{elements: ^e}} = Tle.decode(b)
    end

    for {k, x} <- [
          catalog_number: -1,
          catalog_number: 100_000,
          catalog_number: 340_000,
          classification: "X",
          ephemeris_type: 4,
          international_designator: "2057-001A",
          international_designator: "1956-000A",
          international_designator: "2000-001ABCD",
          international_designator: "2000-001a",
          element_set_number: 10000,
          revolution_number: 100_000,
          inclination_deg: 181,
          raan_deg: -1,
          mean_anomaly_deg: 361,
          argument_of_perigee_deg: 361,
          eccentricity: -0.01,
          mean_motion_rev_per_day: 0,
          bstar: 999_995_000,
          mean_motion_ddot_over_6: -1.0e9,
          mean_motion_dot_over_2: -1,
          frame: nil,
          epoch: %{@e.epoch | scale: :tai}
        ] do
      assert {:error, %EncodeError{field: ^k, line: l, columns: %Range{}}} =
               Tle.encode(Map.put(@e, k, x))

      assert l in [1, 2]
    end

    for k <- [:mean_motion_dot_over_2, :mean_motion_ddot_over_6, :revolution_number] do
      e = Map.put(@e, k, nil)
      assert {:error, %{field: ^k, reason: :missing}} = Tle.encode(e)
      assert {:ok, b} = Tle.encode(e, missing: :zero)
      assert Map.fetch!(elem(Tle.decode(b), 1).elements, k) == 0
    end

    for x <- [
          "",
          " leading",
          "trailing ",
          "#name",
          "1 name",
          "2 name",
          "0 name",
          "a\nb",
          "é",
          String.duplicate("1", 68)
        ] do
      assert {:error, %{field: :object_name}} = Tle.encode(%{@e | object_name: x})
    end

    assert {:error, _} = Tle.encode(@e, name_width: 2)
    e = %{@e | object_name: "#name"}
    assert {:ok, b} = Tle.encode(e, name_line: :zero)
    assert {:ok, %{elements: ^e}} = Tle.decode(b)

    assert {:ok, %{rows_written: 2, skipped: [{1, _, %{row: 1}}], output: out}} =
             Tle.encode_many([@e, e, @e], [], on_row_error: :skip)

    assert IO.iodata_to_binary(out) == :binary.copy(elem(Tle.encode(@e), 1), 2)
  end

  test "exact grid oracle across adjacent binary64 inputs" do
    for {key, p, base} <-
          [
            inclination_deg: {4, 1234},
            raan_deg: {4, 1562},
            mean_anomaly_deg: {4, 3456},
            argument_of_perigee_deg: {4, 2222},
            eccentricity: {7, 9_999_999},
            mean_motion_rev_per_day: {8, 9_999_999_999},
            mean_motion_dot_over_2: {8, 99_999_999},
            bstar: {9, 99999},
            mean_motion_ddot_over_6: {14, 0}
          ]
          |> Enum.map(fn {k, {p, b}} -> {k, p, b} end),
        x <- adjacent((base + 0.5) / Integer.pow(10, p)) do
      scale = Integer.pow(10, p)
      {a, d} = Float.ratio(x)
      {i, r} = {div(a * scale, d), rem(a * scale, d)}
      n = if r * 2 > d or (r * 2 == d and rem(i, 2) == 1), do: i + 1, else: i
      result = Tle.encode(Map.put(@e, key, x))

      if (key in [:eccentricity, :mean_motion_dot_over_2] and n >= scale) or
           (key == :mean_motion_rev_per_day and n >= 100 * scale) do
        assert {:error, %{field: ^key, reason: :overflow}} = result
      else
        assert {:ok, bytes} = result
        assert Map.fetch!(elem(Tle.decode(bytes), 1).elements, key) == n / scale
      end
    end

    for x <- [1.0e-14, -1.0e-14, 999_990_000.0, 123_450.0] do
      assert {:ok, b} = Tle.encode(%{@e | bstar: x})
      assert elem(Tle.decode(b), 1).elements.bstar == x
    end
  end

  defp adjacent(x) do
    <<i::64>> = <<x::float>>

    for j <- (i - 1)..(i + 1) do
      <<v::float>> = <<j::64>>
      v
    end
  end

  test "integer epoch grid, leap-year carry and window before and after rounding" do
    for {year, fs, expected} <- [
          {1957, 0, "57001.00000000"},
          {2000, 432_000_000_000, "00001.00000000"},
          {2000, 1_296_000_000_000, "00001.00000002"},
          {2001, -1, "01001.00000000"},
          {1957, -1, nil},
          {2057, -1, nil},
          {2057, -432_000_000_001, "56366.99999999"}
        ] do
      s =
        (:calendar.date_to_gregorian_days({year, 1, 1}) -
           :calendar.date_to_gregorian_days({2000, 1, 1})) * 86400 - 43200

      result = Tle.encode(%{@e | epoch: Epoch.new!(s, fs, :utc)})

      if expected do
        assert {:ok, b} = result
        assert String.contains?(b, expected)
      else
        assert {:error, %{field: :epoch, reason: :out_of_window}} = result
      end
    end
  end
end
