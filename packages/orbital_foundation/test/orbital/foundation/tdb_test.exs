defmodule Orbital.Foundation.TdbTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Epoch, SurfaceSite, TimeScale}

  @tdb Path.expand("../../../../orbital_fixtures/standard_suites/frames/tdb.json", __DIR__)
  @epochs Path.expand("../../fixtures/epoch_reference.json", __DIR__)

  test "offsets and split-date TCG and TCB chains against PyERFA" do
    %{"sites" => sites, "rows" => rows} =
      File.read!(@tdb) |> JSON.decode!()

    assert length(rows) >= 230

    for [s, ut, geo, a, b, c, tcg, tcb] <- rows do
      assert_in_delta TimeScale.tdb_minus_tt(s), geo, 9.3e-6
      tt = Epoch.new!(s, :tt)
      options = [tdb_model: :fairhead_bretagnon]
      g = Epoch.convert!(tt, :tcg)
      bary = Epoch.convert!(g, :tcb, options)
      assert_in_delta Epoch.diff(g, Epoch.new!(s, :tcg)), tcg, 1.0e-12
      assert_in_delta Epoch.diff(bary, Epoch.new!(s, :tcb)), tcb, 1.0e-12
      assert_in_delta Epoch.diff(bary, %{g | scale: :tcb}), tcb - tcg, 1.0e-12

      local =
        Enum.zip_with(sites, [a, b, c], fn site, x ->
          {{:fairhead_bretagnon, List.to_tuple(site), ut}, x}
        end)

      for {model, expected} <- [{:fairhead_bretagnon, geo} | local] do
        assert_in_delta TimeScale.tdb_minus_tt(s, model), expected, 1.0e-12
        opts = [tdb_model: model]
        tdb = Epoch.convert!(tt, :tdb, opts)
        assert_in_delta Epoch.diff(tdb, Epoch.new!(s, :tdb)), expected, 1.0e-12
        back = Epoch.convert!(tdb, :tt, opts)
        assert abs(Epoch.diff(back, tt)) <= 6.0e-13
        assert abs(Epoch.diff(Epoch.convert!(back, :tdb, opts), tdb)) <= 6.0e-13
      end
    end
  end

  test "default and explicit Circular 179 match the original seven-term route exactly" do
    for row <- JSON.decode!(File.read!(@epochs))["vectors"],
        {src, dst, sign} <- [{:tt, :tdb, 1}, {:tdb, :tt, -1}] do
      e = Epoch.new!(row["seconds"], row["fs"], src)
      expected = Epoch.add(%{e | scale: dst}, sign * row["offsets"]["tttdb"])
      assert Epoch.convert!(e, dst) === expected
      assert Epoch.convert!(e, dst, tdb_model: :circular_179) === expected
    end
  end

  test "all scale pairs compose with explicit models and continuous UT1" do
    for model <- [
          :circular_179,
          :fairhead_bretagnon,
          {:fairhead_bretagnon, {0.4, 6300, -700}, 0.15}
        ],
        src <- Epoch.scales(),
        dst <- Epoch.scales() do
      opts = [ut1_tai: -36.8, tdb_model: model]
      e = Epoch.new!(800_000_000, 123_456_789_012_345, src)
      out = Epoch.convert!(e, dst, opts)
      assert abs(Epoch.diff(Epoch.convert!(out, src, Enum.reverse(opts)), e)) <= 1.0e-12

      if src in [:tdb, :tcb] != dst in [:tdb, :tcb] and model != :circular_179 do
        refute out == Epoch.convert!(e, dst, ut1_tai: -36.8)
      end
    end
  end

  test "observer geometry, independent UT1 inputs and invalid options" do
    {east, u, v} = site = TimeScale.tdb_observer(SurfaceSite.new!(:site, 0, -90, altitude_km: 1))
    assert_in_delta east, -:math.pi() / 2, 1.0e-15
    assert_in_delta u, 6379.137, 1.0e-10
    assert v == 0
    e = Epoch.new!(0, :tt)

    for bad <- [
          :unknown,
          {:fairhead_bretagnon, site, 1},
          {:fairhead_bretagnon, site, -0.1},
          {:fairhead_bretagnon, {0, -1, 1}, 0},
          {:fairhead_bretagnon, site}
        ] do
      assert {:error, :invalid_conversion_options} = Epoch.convert(e, :tdb, tdb_model: bad)
    end

    assert {:error, :invalid_conversion_options} =
             Epoch.convert(e, :tdb, tdb_model: :circular_179, tdb_model: :fairhead_bretagnon)

    assert {:error, :missing_ut1_utc} =
             Epoch.convert(Epoch.new!(0, :ut1), :tdb, tdb_model: {:fairhead_bretagnon, site, 0.5})
  end
end
