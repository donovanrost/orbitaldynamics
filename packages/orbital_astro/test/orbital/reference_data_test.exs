defmodule Orbital.Astro.ReferenceDataTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.ReferenceData
  alias Orbital.Astro.ReferenceData.SpaceWeather
  alias Orbital.Astro.EarthOrientation.Series
  alias Orbital.Foundation.{Epoch, LeapSeconds, LeapSecondTable}

  @c04 "test/fixtures/earth_orientation/c04.txt"
  @sw "test/fixtures/reference_data/synthetic_sw.csv"
  @list Application.app_dir(:orbital_foundation, "priv/leap-seconds.list")
  @dat "../orbital_foundation/test/support/Leap_Second.dat"

  defp ingest(format, bytes, opts \\ []),
    do: ReferenceData.ingest(format, bytes, [source: "test"] ++ opts)

  defp covers?(%{"first_mjd" => a, "last_mjd" => b, "bounds" => bounds}, t),
    do: t >= a and (t < b or (bounds in ["closed", "node"] and t == b))

  test "every reader returns exact byte identity and comparable coverage and quality" do
    for {format, path} <- [
          eop_c04: @c04,
          finals2000a: "priv/reference_data/finals2000A.daily",
          leap_second_dat: @dat,
          leap_seconds_list: @list,
          celestrak_sw_csv: @sw
        ] do
      bytes = File.read!(path)
      assert {:ok, r} = ingest(format, bytes)
      assert r.dataset.sha256 == Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)
      assert r.dataset.byte_count == byte_size(bytes)

      for {_, segments} <- r.report["segments"], segment <- segments do
        t = segment["first_mjd"]
        assert covers?(segment, t)
        assert Enum.any?(r.report["coverage"], &covers?(&1, t))

        assert Enum.any?(r.report["coverage"], fn interval ->
                 interval["first_mjd"] <= t and interval["last_mjd"] >= segment["last_mjd"]
               end)

        assert is_binary(segment["status"])
      end
    end

    for kind <- [:leap_seconds, :earth_orientation],
        do: assert({:ok, _} = ReferenceData.bundled(kind))

    assert {:error, :not_bundled} = ReferenceData.bundled(:space_weather)
  end

  test "both leap publications match the compiled table, including NTP internal integrity" do
    bytes = File.read!(@list)
    {:ok, r} = ingest(:leap_seconds_list, bytes)
    {:ok, dat} = ingest(:leap_second_dat, File.read!(@dat))
    assert r.value.rows == dat.value.rows
    assert :identical == LeapSeconds.reconcile(r.value)

    assert {:extends_validity, ~D[2028-01-01]} ==
             LeapSeconds.reconcile(%{r.value | expires_on: ~D[2028-01-01]})

    assert {:older_validity, ~D[2020-01-01]} ==
             LeapSeconds.reconcile(%{r.value | expires_on: ~D[2020-01-01]})

    assert {:error, {:leap_second_table_conflict, _}} =
             LeapSeconds.reconcile(%{r.value | rows: Enum.drop(r.value.rows, -1)})

    assert LeapSecondTable.tai_minus_utc(r.value, 0) == LeapSeconds.tai_minus_utc(0)

    assert {:error, :invalid_leap_hash} =
             ingest(:leap_seconds_list, Regex.replace(~r/^(#\$\s*\d+)\d$/m, bytes, "\\g{1}0"))

    assert {:error, :missing_leap_metadata} =
             ingest(:leap_seconds_list, Regex.replace(~r/^#h.*$/m, bytes, ""))
  end

  test "leap grammar validates calendar agreement, initial offset, steps and expiry" do
    original = File.read!(@dat)

    for {a, b} <- [
          {"41317.0", "41316.0"},
          {"1972       10", "1972       11"},
          {"41499.0    1", "41500.0    2"},
          {"1972       11", "1972       12"},
          {"28 June 2027", "1 January 2017"}
        ] do
      assert {:error, _} = ingest(:leap_second_dat, String.replace(original, a, b))
    end

    # An additional legal negative leap on 2017-02-01.
    assert {:ok, r} = ingest(:leap_second_dat, original <> "57785.0 1 2 2017 36\n")
    assert {:error, {:leap_second_table_conflict, _}} = LeapSeconds.reconcile(r.value)
    list = File.read!(@list)
    # A negative final step satisfies the grammar but changes one hashed digit.
    assert {:error, :invalid_leap_hash} =
             ingest(
               :leap_seconds_list,
               String.replace(list, "3692217600      37", "3692217600      35")
             )
  end

  test "weather grammar checks cadence, phase order, headers and historical Kp grid" do
    bytes = File.read!(@sw)

    for {a, b} <- [
          {"2000-01-02", "2000-01-04"},
          {"2000-02-01", "2000-02-02"},
          {"2000-03-01", "2000-04-01"},
          {"KP_SUM", "SUM"},
          {"OBS", "PRD"}
        ] do
      assert {:error, _} = ingest(:celestrak_sw_csv, String.replace(bytes, a, b, global: false))
    end

    [header, obs, int, prd | _] = String.split(bytes, "\n")
    invalid_kp = fn row -> String.replace(row, ",10,", ",24,", global: false) end
    assert {:error, _} = ingest(:celestrak_sw_csv, Enum.join([header, invalid_kp.(obs)], "\n"))

    assert {:ok, _} =
             ingest(:celestrak_sw_csv, Enum.join([header, obs, int, invalid_kp.(prd)], "\n"))

    assert {:error, _} =
             ingest(
               :celestrak_sw_csv,
               Enum.join([header, String.replace(obs, ",OBS,", ",PRD,"), int], "\n")
             )
  end

  test "CRLF preserves reference values and report semantics" do
    for {format, path} <- [
          eop_c04: @c04,
          finals2000a: "priv/reference_data/finals2000A.daily",
          leap_second_dat: @dat,
          leap_seconds_list: @list,
          celestrak_sw_csv: @sw
        ] do
      lf = File.read!(path) |> String.replace("\r\n", "\n")
      {:ok, a} = ingest(format, lf)
      {:ok, b} = ingest(format, String.replace(lf, "\n", "\r\n"))
      assert a.report == b.report
      refute a.dataset.sha256 == b.dataset.sha256

      if is_struct(a.value, Series) do
        assert a.value.columns == b.value.columns
        assert a.value.sigmas == b.value.sigmas
      else
        assert a.value == b.value
      end
    end
  end

  test "C04 row mapping, formal uncertainties, and pre-1972 coverage" do
    bytes = File.read!(@c04)
    {:ok, r} = ingest(:eop_c04, bytes, subdaily: [])
    utc = Epoch.new!((57754 - 51544.5) * 86400, :utc)
    {:ok, p, e} = Series.sample(r.value, utc)
    assert_in_delta p.supplied.ut1_utc_s, 0.5912870, 1.0e-13
    assert p.supplied.xp_arcsec == 0.080549
    assert p.supplied.yp_arcsec == 0.263128
    assert_in_delta p.supplied.dx_mas, 0.120, 1.0e-12
    assert_in_delta p.supplied.dy_mas, -0.168, 1.0e-12
    assert p.supplied.lod_s == 0.0009962
    refute Map.has_key?(e, :formal_errors)

    assert %{
             "ut1_utc_s" => 0.0000146,
             "dx_mas" => 0.089,
             "dy_mas" => 0.089,
             "x_rate_arcsec_per_day" => 0.000084,
             "y_rate_arcsec_per_day" => 0.000102
           } = Series.node_sigmas(r.value, 57754)

    assert r.report["formal_errors"]["dx_mas"]["published"] == %{"observed" => 4}
    early = File.read!("test/fixtures/earth_orientation/c04_start.txt")
    {:ok, r} = ingest(:eop_c04, early)
    assert hd(r.report["file_coverage"])["first_mjd"] == 41316
    assert hd(r.report["coverage"])["first_mjd"] == 41317
    assert [%{"status" => "absent"}] = r.report["segments"]["celestial_pole"]

    assert {:error, {:observed_eop_required, _}} =
             Series.sample(r.value, Epoch.new!((41317 - 51544.5) * 86400, :utc), :reject)

    assert {:error, :insufficient_usable_c04_samples} =
             ingest(
               :eop_c04,
               early
               |> String.trim_trailing()
               |> String.split("\n")
               |> Enum.drop(-1)
               |> Enum.join("\n")
             )

    for {a, b} <- [{"0h UTC", "12h UTC"}, {"dX(", "dPsi("}],
        do:
          assert(
            {:error, :unsupported_c04_header} = ingest(:eop_c04, String.replace(bytes, a, b))
          )
  end

  test "space weather preserves rounded published fields, flux statuses, monthly nodes and gaps" do
    bytes = File.read!(@sw)
    {:ok, r} = ingest(:celestrak_sw_csv, bytes, retrieved_at: ~U[2000-01-02 09:00:00Z])
    assert [%{"first_mjd" => 51547, "last_mjd" => 51575}] = r.report["gaps"]
    {:ok, _, q} = SpaceWeather.lookup(r.value, ~D[2000-01-02])
    assert q == %{"f10_7" => "interpolated", "geomagnetic" => "unclassified"}
    {:ok, _, q} = SpaceWeather.lookup(r.value, ~D[2000-01-03])
    assert q["geomagnetic"] == "forecast"
    {:ok, _, q} = SpaceWeather.lookup(r.value, ~D[2000-02-01])
    assert q == %{"f10_7" => "predicted_monthly", "geomagnetic" => "absent"}
    assert {:error, :no_sample} = SpaceWeather.lookup(r.value, ~D[2000-02-02])
    {:ok, r} = ingest(:celestrak_sw_csv, bytes)
    {:ok, _, q} = SpaceWeather.lookup(r.value, ~D[2000-01-03])
    assert q["geomagnetic"] == "unclassified"
    header = hd(String.split(bytes, "\n"))

    sample =
      "2000-01-01,2272,7,53,47,40,33,43,30,43,37,327,56,39,27,18,32,15,32,22,30,1.3,6,71,129.9,125.6,OBS,166.2,179.0,161.1,175.0"

    {:ok, r} = ingest(:celestrak_sw_csv, header <> "\n" <> sample)
    {:ok, row, _} = SpaceWeather.lookup(r.value, ~D[2000-01-01])
    assert {row["KP_SUM"], row["AP_AVG"], row["F10.7_ADJ_LAST81"]} == {327, 30, 175.0}

    for {a, b} <- [{",53,", ",52,"}, {",56,", ",57,"}, {",129.9,", ",-1,"}] do
      assert {:error, {:invalid_space_weather_row, 2}} =
               ingest(:celestrak_sw_csv, header <> "\n" <> String.replace(sample, a, b))
    end
  end
end
