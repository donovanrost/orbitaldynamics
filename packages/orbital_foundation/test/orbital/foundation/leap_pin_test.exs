defmodule Orbital.Foundation.LeapPinTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Epoch, LeapSeconds, TimeScale, LeapSecondTable}
  alias Orbital.Artifact.Encoding

  @bytes File.read!("test/support/Leap_Second.dat")
  @future String.replace(@bytes, "28 June 2027", "1 January 2028") <> "61587.0 1 7 2027 38\n"
  @short Regex.replace(~r/    57754.*\n/, @bytes, "")
  @older String.replace(@short, "28 June 2027", "1 January 2017")
  defp pin(bytes), do: LeapSeconds.pin(bytes, :leap_second_dat, Encoding.sha256_hex(bytes))

  test "ERFA split Julian dates on both sides of an insertion and a historical cutoff" do
    {:ok, h} = pin(@future)
    {:ok, old} = pin(@older)
    assert {:extends_history, _} = h.relation
    assert {:older_validity, _} = old.relation

    for c <- :json.decode(File.read!("test/fixtures/leap_reference.json")) do
      tai = c["tai"]

      if c["leap"] do
        assert {:error, :unrepresentable_utc_leap_second} = TimeScale.tai_to_utc(tai, h)
      else
        {midnight, table} = if c["year"] == 2027, do: {867_672_000, h}, else: {536_500_800, old}
        utc = midnight + c["delta"]
        assert_in_delta TimeScale.utc_to_tai(utc, table), tai, 2.5e-7
        assert_in_delta TimeScale.tai_to_utc(tai, table), utc, 2.5e-7

        assert_in_delta Epoch.to_seconds(
                          Epoch.convert!(Epoch.new!(utc, :utc), :tai, leap_seconds: table)
                        ),
                        tai,
                        2.5e-7

        if c["delta"] >= 0, do: assert(TimeScale.utc_to_tai(utc) == utc + 37)
      end
    end

    assert {:error, :utc_before_table} = TimeScale.utc_to_tai(-1_300_000_000, h)
    assert {:error, :utc_before_table} = TimeScale.tai_to_utc(-1_300_000_000, h)
  end

  test "compiled handle preserves all routes and pinned DUT1 options work in either order" do
    for src <- Epoch.scales(), dst <- Epoch.scales() do
      e = Epoch.new!(867_672_100.0, src)

      assert Epoch.convert(e, dst, ut1_utc: 0.2) ==
               Epoch.convert(e, dst, ut1_utc: 0.2, leap_seconds: LeapSeconds.table())
    end

    {:ok, h} = pin(@future)
    e = Epoch.new!(867_672_038, :tai)

    assert Epoch.convert!(e, :ut1, leap_seconds: h, ut1_utc: 0.25) ==
             Epoch.new!(867_672_000.25, :ut1)

    assert Epoch.convert!(Epoch.new!(867_672_000.25, :ut1), :tai, ut1_utc: 0.25, leap_seconds: h) ==
             e

    assert {:error, :missing_ut1_utc} = Epoch.convert(e, :ut1, leap_seconds: h)
  end

  test "only verified, consistent histories can become conversion handles" do
    assert {:error, :source_digest_mismatch} =
             LeapSeconds.pin(@future, :leap_second_dat, LeapSeconds.dataset().sha256)

    assert {:error, {:leap_second_table_conflict, _}} = pin(@bytes <> "57785.0 1 2 2017 36\n")

    for bytes <- [
          String.replace(@future, "61587.0 1 7 2027", "61406.0 1 1 2027"),
          @short,
          String.replace(@bytes, "57754.0    1  1 2017", "57785.0    1  2 2017")
        ] do
      assert {:error, {:leap_second_table_conflict, _}} = pin(bytes)
    end

    {:ok, raw} = LeapSecondTable.parse(@bytes, :leap_second_dat)

    assert {:error, :invalid_conversion_options} =
             Epoch.convert(Epoch.new!(0, :utc), :tai, leap_seconds: raw)
  end
end
