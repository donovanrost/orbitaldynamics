defmodule Orbital.Ccsds.EpochTest do
  use ExUnit.Case, async: true
  alias Orbital.Ccsds.Epoch, as: CalendarEpoch
  alias Orbital.Foundation.Epoch

  test "Gregorian reference dates round trip through exact calendar text" do
    reference =
      Path.expand("../../orbital_foundation/test/fixtures/epoch_reference.json", __DIR__)

    for row <- JSON.decode!(File.read!(reference))["vectors"],
        scale <- [:tai, :tt, :tcg, :tdb, :tcb, :ut1, :utc, :gps] do
      text = row["text"] <> if(scale == :utc, do: "Z", else: "")
      epoch = Epoch.new!(row["seconds"], row["fs"], scale)

      assert {:ok, ^epoch} = CalendarEpoch.to_epoch(text, String.upcase(Atom.to_string(scale)))
      assert CalendarEpoch.format(epoch) == text
    end
  end

  test "pre-1960 count labels round trip without assigning an atomic instant" do
    text = "1958-03-17T12:00:00.125000Z"
    assert {:ok, {s, "125000", false} = parts} = CalendarEpoch.parts(text, "UTC")
    assert {^s, true, "125"} = Orbital.Foundation.CalendarTime.ordering_key(parts)
    assert {:ok, e} = CalendarEpoch.to_epoch(text, "UTC")
    assert CalendarEpoch.format(e) == text
    assert CalendarEpoch.format(e, 1) == "1958-03-17T12:00:00.1Z"
    assert {:error, :utc_before_table} = CalendarEpoch.elapsed(text, text, "UTC")
    assert {:error, :utc_before_table} = CalendarEpoch.to_tai(text)
    assert {:error, :utc_before_table} = Epoch.convert(e, :tai)
    assert {:error, :invalid_leap_second} = CalendarEpoch.to_epoch("1959-12-31T23:59:60Z", "UTC")
  end

  test "formatting a deleted count reports the UTC error" do
    {:ok, midnight} = CalendarEpoch.to_epoch("1961-08-01T00:00:00Z", "UTC")

    assert_raise ArgumentError, ~r/nonexistent_utc/, fn ->
      CalendarEpoch.format(Epoch.add(midnight, -0.03))
    end
  end

  test "civil leap labels project to TAI without changing a segment scale" do
    label = "2016-366T23:59:60.5Z"
    assert {:error, :unrepresentable_utc_leap_second} = CalendarEpoch.to_epoch(label, "UTC")
    assert {:ok, t} = CalendarEpoch.to_tai(label)
    assert t == Epoch.new!(536_500_836.5, :tai)
    assert {:ok, 1.5} = CalendarEpoch.elapsed(label, "2016-12-31T23:59:59", "UTC")

    assert {:ok, 1.000000015} =
             CalendarEpoch.elapsed("1961-01-01T00:00:01", "1961-01-01T00:00:00", "UTC")

    assert {:ok, 1.0e-18} =
             CalendarEpoch.elapsed(
               "2016-366T23:59:60.000000000000000001",
               "2016-366T23:59:60",
               "UTC"
             )
  end

  test "explicit precision rounds ties to even including a calendar carry" do
    for {text, digits, result} <- [
          {"1999-12-31T23:59:59.5", 0, "2000-01-01T00:00:00"},
          {"2000-01-01T00:00:00.5", 0, "2000-01-01T00:00:00"},
          {"2100-02-28T23:59:59.999999999999995", 14, "2100-03-01T00:00:00.00000000000000"},
          {"2026-01-01T00:00:00.125", 2, "2026-01-01T00:00:00.12"}
        ] do
      assert {:ok, epoch} = CalendarEpoch.to_epoch(text, "TAI")
      assert CalendarEpoch.format(epoch, digits) == result
    end
  end

  test "only insignificant excess digits are accepted for an instant" do
    text = "2000-01-01T12:00:00.000000000000001"
    assert CalendarEpoch.to_epoch(text <> "00", "TAI") == {:ok, Epoch.new!(0, 1, :tai)}
    assert CalendarEpoch.to_epoch(text <> "1", "TAI") == {:error, :excess_epoch_precision}
  end
end
