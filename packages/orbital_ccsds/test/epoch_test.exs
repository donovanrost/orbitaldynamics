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
