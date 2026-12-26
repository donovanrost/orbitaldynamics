defmodule Orbital.OrbitData.SP3Test do
  use ExUnit.Case, async: true
  alias Orbital.OrbitData.SP3
  alias Orbital.Foundation.Epoch

  @header """
  #dP2000  1  1 12  0  0.12345678       1 ORBIT IGS20 FIT  TST
  ## 1042 561600.12345678   300.00000000 51544     0.500000000
  +    1   G01
  %c M  cc GPS
  *  2000  1  1 12  0  0.12345678
  """
  @position "PG01  12345.000000      0.000000 -23456.000000 999999.999999                  MP\n"
  @sample @header <> @position <> "EP  1\nEOF\n"

  test "exact epochs, fixed columns, flags, correlations and missing records" do
    for version <- ["c", "d"] do
      assert {:ok, data} = SP3.parse(String.replace(@sample, "#d", "#" <> version))

      assert %{
               version: ^version,
               frame: "IGS20",
               agency: "TST",
               satellites: ["G01"],
               epoch_count: 1,
               interval_s: 300.0
             } = data

      assert [{epoch, %{"G01" => record}}] = data.epochs
      assert epoch == Epoch.new!(0, 123_456_780_000_000, :gps)

      assert %{
               manoeuvre: true,
               predicted: true,
               clock_missing: true,
               position_km: pos
             } = record

      assert pos == {12345.0, 0.0, -23456.0}
    end

    assert {:ok, %{epochs: [{_, %{"G01" => %{position_km: nil, clock_missing: false}}}]}} =
             SP3.parse(@header <> "PG01" <> String.duplicate("      0.000000", 4) <> "\nEOF")

    assert {:ok, %{epochs: [{_, empty}], satellites: []}} =
             SP3.parse(String.replace(@header, "1   G01", "0     0") <> "EOF")

    assert empty == %{}
  end

  test "reject unsupported or inconsistent files" do
    assert {:error, :velocity_product} = SP3.parse(String.replace(@sample, "#dP", "#dV"))

    for bad <- [
          @header,
          @header <> "EOF",
          String.replace(@sample, "GPS", "XYZ"),
          String.replace(@sample, "PG01", "PG02"),
          String.replace(@sample, "12345.", "abcde."),
          String.replace(@sample, "*  2000", "*  2001"),
          String.replace(@sample, "EOF", "")
        ] do
      assert {:error, :invalid_sp3} = SP3.parse(bad)
    end
  end
end
