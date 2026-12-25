defmodule Orbital.Astro.EarthOrientationUncertaintyTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.EarthOrientation.Series
  alias Orbital.Astro.ReferenceData.{Checks, Policy}
  alias Orbital.Foundation.Epoch

  @daily File.read!("priv/reference_data/finals2000A.daily")
  defp tai(day), do: (day - 51544.5) * 86400 + 37

  defp point(s, day) do
    {:ok, result} = Series.uncertainty_at(s, Epoch.new!(tai(day), :tai))
    result
  end

  test "published errors keep their units, independent flags and blanks" do
    {:ok, s} = Series.parse(@daily)

    assert Series.node_sigmas(s, 61293) == %{
             "xp_arcsec" => 0.000026,
             "yp_arcsec" => 0.000027,
             "ut1_utc_s" => 0.0000166,
             "lod_s" => 0.0094 / 1000,
             "dx_mas" => 0.057,
             "dy_mas" => 0.040
           }

    assert Series.node_sigmas(s, 61382)["lod_s"] == nil

    assert Series.node_sigmas(s, 61383) == %{
             "xp_arcsec" => 0.000600,
             "yp_arcsec" => 0.000411,
             "ut1_utc_s" => 0.0000432,
             "lod_s" => nil,
             "dx_mas" => 0.128,
             "dy_mas" => 0.160
           }

    assert Series.node_sigmas(s, 61472)["dx_mas"] == nil
    assert [%{reason: :absent_value}] = point(s, 61472)["dx_mas"].unavailable
    {:ok, fk} = Series.parse(File.read!("test/fixtures/fk5/finals1980.txt"), format: :finals1980)
    assert %{"dpsi_mas" => 0.455, "deps_mas" => 0.166} = Series.node_sigmas(fk, 53099)

    for invalid <- ["-0.000026", " 0.00x026"] do
      bad = String.replace(@daily, " 0.000026", invalid, global: false)
      assert {:error, {:invalid_eop_record, 1}} = Series.parse(bad)
      {:ok, b} = Series.parse(bad, column_set: :bulletin_b)
      assert Enum.all?(Series.node_sigmas(b, 61293), fn {_, v} -> is_nil(v) end)
    end
  end

  test "mixed boundaries and exact-node one-sided LOD" do
    {:ok, s} = Series.parse(@daily)
    assert_in_delta point(s, 61382.25)["xp_arcsec"].by_status.mixed.sigma, 0.00018075, 1.0e-18
    assert_in_delta point(s, 61381)["lod_s"].max, 0.0000212, 1.0e-18
    assert_in_delta point(s, 61381.5)["lod_s"].max, 0.000058, 1.0e-18
    {:ok, r} = Series.uncertainty(s, [{tai(61381), tai(61382)}])
    assert_in_delta r["lod_s"].by_status.mixed.sigma, 0.0000798, 1.0e-18
    assert_in_delta r["lod_s"].by_status.observed.sigma, 0.000058, 1.0e-18
    {:ok, r} = Series.uncertainty(s, [{tai(61382), tai(61383)}])
    assert r["xp_arcsec"].by_status.mixed == %{tai_s: tai(61383), sigma: 0.0006}
    assert_in_delta point(s, 61383)["lod_s"].max, 0.0000912, 1.0e-18
  end

  test "cubic supremum uses the outer nodes with absolute weights" do
    rows = @daily |> String.split("\n") |> Enum.take(4)

    bytes =
      Enum.zip_with(rows, ~w(0.0000142 0.0000146 0.0000214 0.0000366), fn row, ut ->
        <<prefix::binary-size(68), _::binary-size(10), tail::binary>> = row
        prefix <> " " <> ut <> tail
      end)
      |> Enum.join("\n")

    {:ok, s} = Series.parse(bytes)
    assert_in_delta point(s, 61294.5)["ut1_utc_s"].max, 0.000023425, 1.0e-18
    {:ok, s} = Series.parse(@daily)
    {:ok, r} = Series.uncertainty(s, [{tai(61380), tai(61381)}])
    assert r["dx_mas"].max == 1.25 * 0.128
    assert_in_delta r["dx_mas"].by_status.predicted.tai_s, tai(61380.5), 1.0e-6
    {:ok, s} = Series.parse(String.replace(bytes, " 0.0000142", "          "))
    assert point(s, 61294)["ut1_utc_s"].max == 0.0000146
    assert [%{reason: :unpublished}] = point(s, 61294.5)["ut1_utc_s"].unavailable
  end

  test "an asymmetric cubic peaks away from the midpoint and respects disjoint spans" do
    # Only the left outer error is nonzero, giving f(1-f)(2-f)/6.
    rows = @daily |> String.split("\n") |> Enum.take(4)

    bytes =
      Enum.map_join(Enum.with_index(rows), "\n", fn {row, i} ->
        <<prefix::binary-size(27), _::binary-size(9), tail::binary>> = row
        prefix <> if(i == 0, do: " 1.000000", else: " 0.000000") <> tail
      end)

    {:ok, s} = Series.parse(bytes)
    a = tai(61294)
    b = tai(61295)
    {:ok, r} = Series.uncertainty(s, [{a, b}])
    peak = r["xp_arcsec"].by_status.observed
    assert_in_delta peak.sigma, 1 / (9 * :math.sqrt(3)), 1.0e-15
    assert_in_delta peak.tai_s, b - 86400 / :math.sqrt(3), 1.0e-6
    {:ok, r} = Series.uncertainty(s, [{a, a + 21600}, {b - 21600, b}])
    assert_in_delta r["xp_arcsec"].max, 0.25 * 0.75 * 1.75 / 6, 1.0e-15
  end

  test "derived daily LOD follows the leap-length TAI bracket and preserves an isolated value" do
    rows =
      File.read!("test/fixtures/earth_orientation/leap.txt") |> String.split("\n", trim: true)

    bytes =
      for {row, i} <- Enum.with_index(rows), into: "" do
        <<prefix::binary-size(79), _::binary-size(14), tail::binary>> = row
        if i in [2, 4], do: prefix <> String.duplicate(" ", 14) <> tail <> "\n", else: row <> "\n"
      end

    {:ok, s} = Series.parse(bytes)
    t = tai(57754)
    {:ok, r} = Series.uncertainty(s, [{t - 86401, t}])
    assert_in_delta r["lod_s"].max, (0.0000078 + 0.0000077) * 86400 / 86401, 1.0e-18
    assert point(s, 57754)["lod_s"].max == 0.0050 / 1000
    assert_in_delta point(s, 57754.5)["lod_s"].max, 0.000014, 1.0e-18
  end

  defp check(s, key, max, action) do
    with {:ok, p} <-
           Policy.parse(%{
             "earth_orientation" => %{
               "formal_error" => %{key => %{"max" => max, "on_exceed" => action}}
             }
           }) do
      Checks.orientation(s, [{tai(61293), tai(61293)}], p.settings)
    end
  end

  test "inclusive limits fail closed when the product has no errors" do
    {:ok, s} = Series.parse(@daily)
    {:ok, b} = Series.parse(@daily, column_set: :bulletin_b)
    <<bits::64>> = <<0.000026::float>>
    <<below::float>> = <<bits - 1::64>>

    for action <- [:warn, :fail],
        {source, max, expected} <- [{s, 0.000026, :pass}, {s, below, action}, {b, 1, action}] do
      {:ok, findings} = check(source, "xp_arcsec", max, Atom.to_string(action))
      assert Enum.find(findings, & &1.limit).outcome == expected
    end

    assert {:error, :formal_error_requires_series} = check(:nominal, "xp_arcsec", 1, "fail")
    assert {:error, {:incompatible_formal_error, _}} = check(s, "deps_mas", 1, "fail")
    assert {:error, _} = check(s, "xp_arcsec", -1, "fail")
  end
end
