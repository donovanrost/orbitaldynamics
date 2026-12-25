defmodule Orbital.Foundation.PrecisionTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.GnssTime
  alias Orbital.Foundation.Epoch

  @reference Path.expand("../../fixtures/epoch_reference.json", __DIR__)
             |> File.read!()
             |> JSON.decode!()
  @scales %{
    "taitt" => {:tai, :tt},
    "tttcg" => {:tt, :tcg},
    "tcgtt" => {:tcg, :tt},
    "tdbtcb" => {:tdb, :tcb},
    "tcbtdb" => {:tcb, :tdb},
    "tttdb" => {:tt, :tdb}
  }

  test "rational arithmetic, JSON and scale offsets against independent vectors" do
    for row <- @reference["vectors"] do
      for scale <- Epoch.scales() do
        a = Epoch.new!(row["seconds"], row["fs"], scale)
        assert {:ok, ^a} = Epoch.to_map(a) |> JSON.encode!() |> JSON.decode!() |> Epoch.from_map()
        b = Epoch.add(a, -2, -987_654_321_098_765)
        assert [b.seconds, b.femtoseconds] == row["shifted"]
        assert Epoch.diff_exact(b, a) == {-3, 12_345_678_901_235}
        assert Epoch.diff(b, a) == -2.987654321098765
        assert Epoch.compare(a, b) == :gt
        assert Enum.sort([a, b], Epoch) == [b, a]

        for target <- Epoch.scales(),
            row["seconds"] > -900_000_000 or
              (target not in [:utc, :glonass, :ut1] and scale not in [:utc, :glonass, :ut1]) do
          result =
            a
            |> Epoch.convert!(target, ut1_utc: -0.3123)
            |> Epoch.convert!(scale, ut1_utc: -0.3123)

          if scale in [:tcg, :tdb, :tcb] or target in [:tcg, :tdb, :tcb] do
            assert abs(Epoch.diff(result, a)) <= 1.0e-12
          else
            assert result == a
          end
        end
      end

      for {key, expected} <- row["offsets"] do
        {from, to} = @scales[key]
        a = Epoch.new!(row["seconds"], row["fs"], from)
        b = Epoch.convert!(a, to)
        assert_in_delta Epoch.diff(b, %{a | scale: to}), expected, 2.0e-11
      end
    end
  end

  test "TAI on both sides of every leap, with ERFA quasi-JD only at millisecond distance" do
    assert length(@reference["leaps"]) == 54

    for [s, ms, offset, tai] <- @reference["leaps"] do
      midnight = Epoch.new!(s, :utc)
      ref = Epoch.new!(s, :tai)
      u = Epoch.add(midnight, 0, ms * 1_000_000_000_000)
      t = Epoch.convert!(u, :tai)
      assert_in_delta Epoch.diff(t, ref), tai, 5.0e-11
      assert Epoch.convert!(t, :utc) == u

      for scale <- Epoch.scales(), target <- Epoch.scales() do
        options = [ut1_utc: -0.3123]
        origin = Epoch.convert!(u, scale, options)
        back = origin |> Epoch.convert!(target, options) |> Epoch.convert!(scale, options)
        assert abs(Epoch.diff(back, origin)) <= 1.0e-12
      end

      edge = Epoch.add(midnight, 0, ms)
      exact = Epoch.add(ref, if(ms < 0, do: offset - 1, else: offset), ms)
      assert Epoch.convert!(edge, :tai) == exact
      assert Epoch.convert!(exact, :utc) == edge

      assert {:error, :unrepresentable_utc_leap_second} =
               Epoch.convert(Epoch.add(ref, offset, -1), :utc)
    end
  end

  test "invalid fields cannot masquerade as normalized instants" do
    refute Epoch.valid?(%{__struct__: Epoch, scale: :utc, seconds: 1})

    for fs <- [-1, 0.5, 1_000_000_000_000_000] do
      invalid = %{Epoch.new!(1, :utc) | femtoseconds: fs}
      refute Epoch.valid?(invalid)
      assert {:error, :invalid_epoch} = Epoch.from_map(Epoch.to_map(invalid))
      assert {:error, :invalid_epoch_or_scale} = Epoch.convert(invalid, :tai)
    end
  end

  test "signed differences, normalization and repeated nanosecond ticks" do
    a = Epoch.new!(3_155_760_000, :tai)
    b = Epoch.add(a, 0, -1)
    assert Epoch.diff(b, a) == -1.0e-15
    assert Epoch.diff(a, b) == 1.0e-15
    assert Epoch.new!(a.seconds + 1, -1_000_000_000_000_001, :tai) == b
    assert Epoch.compare(b, a) == :lt

    assert Epoch.add(a, 0, 100_000_000_000) ==
             Enum.reduce(1..100_000, a, fn _, e -> Epoch.add(e, 1.0e-9) end)

    assert_raise FunctionClauseError, fn -> Epoch.diff(a, %{a | scale: :tt}) end
    assert {:ok, e} = GnssTime.from_week(:gps, 2048, 604_799, 999_999_999_999_999)
    assert GnssTime.week(e) == {:ok, {2048, 604_799, 999_999_999_999_999}}
  end
end
