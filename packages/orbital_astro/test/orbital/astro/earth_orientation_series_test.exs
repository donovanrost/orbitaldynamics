defmodule Orbital.Astro.EarthOrientationSeriesTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.EarthOrientation
  alias EarthOrientation.{Series, Timeline}
  alias Orbital.Foundation.{Frame, Epoch}

  @fixtures Path.expand("../../fixtures/earth_orientation", __DIR__)
  defp bytes(name), do: File.read!(Path.join(@fixtures, name))

  defp series(name, opts \\ []) do
    {:ok, s} = Series.parse(bytes(name <> ".txt"), opts)
    s
  end

  defp utc(mjd), do: Epoch.new!((mjd - 51544.5) * 86400, :utc)

  test "packed days require both UTC and offset-adjusted order" do
    day = fn utc, offset -> <<utc::float-native, offset::float-native, 0::512>> end
    assert Series.ordered_days?(series("leap").packed_days)
    first = day.(0, 37)
    assert Series.ordered_days?(first <> day.(86_400, 36))

    for bad <- [
          day.(-1, 39),
          day.(0, 38),
          day.(1, 36),
          day.(1, 35),
          day.(1.0e308, 1.0e308),
          <<0x7FF0000000000000::native-64, 0::576>>,
          <<0>>
        ] do
      refute Series.ordered_days?(first <> bad)
    end

    refute Series.ordered_days?(<<>>)
  end

  test "leap-day interpolation agrees with an independent rational polynomial and ERFA" do
    s = series("leap")

    for ref <- :json.decode(bytes("reference.json")) do
      source = series(ref["excerpt"], subdaily: [])
      epoch = Epoch.add(utc(ref["mjd"]), ref["seconds"])
      {:ok, p, %{stencil: stencil}} = Series.sample(source, epoch)

      for group <- [:ut1, :polar_motion],
          do: assert(Atom.to_string(stencil[group]) == ref["stencil"])

      for k <- [:ut1_utc_s, :xp_arcsec, :yp_arcsec, :dx_mas, :dy_mas],
          Map.has_key?(ref, Atom.to_string(k)) do
        assert_in_delta p.supplied[k], ref[Atom.to_string(k)], 1.0e-10
      end

      if expected = ref["position_km"] do
        {:ok, tl} = Timeline.prepare(source, utc(ref["mjd"]), utc(ref["mjd"] + 1))
        {:ok, r} = Timeline.rotation_at(tl, epoch, Frame.gcrf())
        pos = EarthOrientation.position(r, {7000, -500, 1100}, :forward)
        for {x, y} <- Enum.zip(Tuple.to_list(pos), expected), do: assert_in_delta(x, y, 0.000001)
      end
    end

    for e <- [utc(57751), Epoch.add(utc(57754), -0.05), utc(57754), utc(57756)] do
      {:ok, p, _} = Series.sample(s, e)
      ut = Epoch.convert!(e, :ut1, ut1_utc: p.supplied.ut1_utc_s)
      {:ok, tai} = Series.to_tai(s, ut)
      assert_in_delta Epoch.to_seconds(tai), Epoch.to_seconds(Epoch.convert!(e, :tai)), 6.0e-8
    end

    gap = Epoch.add(Epoch.convert!(utc(57754), :tai), -0.5)
    assert {:ok, _, %{bracket_mjd: {57753, 57754}}} = Series.sample(s, gap)
    assert {:ok, excerpt} = EarthOrientation.Finals2000A.excerpt(bytes("leap.txt"), gap, gap)
    assert length(String.split(excerpt, "\n", trim: true)) == 4
    assert {:ok, tl} = Timeline.prepare(s, gap, Epoch.add(gap, 1))
    assert {:ok, r} = Timeline.rotation_at(tl, gap, Frame.gcrf())
    assert {:ok, r2} = Timeline.rotation_at(tl, Epoch.add(gap, 1), Frame.gcrf())
    assert_in_delta Epoch.diff(r2.ut1, r.ut1), 1, 1.0e-6
    assert {:ok, back} = Series.to_tai(s, r.ut1)
    assert_in_delta Epoch.diff(back, gap), 0, 1.0e-10
  end

  test "published leap midnights retain the leap offset after subtracting UT1 drift" do
    series = series("leap", subdaily: [])

    for day <- [57753, 57754] do
      assert {:ok, params, %{stencil: %{ut1: :node}}} = Series.sample(series, utc(day))
      record = Enum.at(String.split(bytes("leap.txt"), "\n"), day - series.first_mjd)
      {published, ""} = Float.parse(String.trim(binary_part(record, 58, 10)))
      assert_in_delta params.supplied.ut1_utc_s, published, 4.0e-15
    end

    {:ok, before, _} = Series.sample(series, utc(57753))
    {:ok, after_leap, _} = Series.sample(series, utc(57754))
    offsets = elem(series.columns, 0)

    continuous_drift =
      elem(offsets, 57754 - series.first_mjd) - elem(offsets, 57753 - series.first_mjd)

    assert_in_delta after_leap.supplied.ut1_utc_s - before.supplied.ut1_utc_s - continuous_drift,
                    1.0,
                    1.0e-14
  end

  test "quality follows each quantity and selects the interpolation stencil" do
    s = series("historical")
    assert {:ok, _, %{status: %{celestial_pole: :predicted}}} = Series.sample(s, utc(44508))

    assert {:ok, _, %{status: %{celestial_pole: :observed}}} =
             Series.sample(s, utc(44509), :reject)

    assert {:ok, _, %{stencil: %{celestial_pole: :linear}, status: %{celestial_pole: :mixed}}} =
             Series.sample(s, utc(44508.5))

    s = series("prediction")
    assert {:ok, _, %{status: %{ut1: :mixed, lod: :derived}}} = Series.sample(s, utc(61377.5))
    assert {:error, {:observed_eop_required, _}} = Series.sample(s, utc(61377.5), :reject)

    assert {:ok, p, %{status: %{celestial_pole: :absent}}} =
             Series.sample(series("absent"), utc(61460))

    assert p.dx_rad == 0
  end

  test "span evidence separates the historical predicted pole from the trailing forecast" do
    assert {:ok, %{max_prediction_lead_days: +0.0, bracket_node_status_counts: counts}} =
             Series.span(series("historical"), utc(44507.5), utc(44509))

    assert counts.celestial_pole == %{predicted: 2, observed: 1}

    assert {:ok, timeline} = Timeline.prepare(series("prediction"), utc(61377), utc(61379.5))

    assert %{max_prediction_lead_days: 10.5, requested_utc_mjd: [61377.0, 61379.5]} =
             Timeline.describe(timeline)
  end

  test "future Bulletin A samples disclose the pinned leap-table expiry" do
    s = series("expiry")
    assert s.provenance.beyond_leap_table_expiry
    assert Timeline.describe(s).leap_table_sha256 == s.provenance.leap_table.sha256
    assert {:ok, _, %{status: %{ut1: :predicted}}} = Series.sample(s, utc(s.first_mjd))
  end

  test "column coverage, snapshot age, content identity and malformed grids" do
    s = series("b_end", column_set: :bulletin_b, retrieved_on: ~D[2026-12-01])
    assert {s.first_mjd, s.last_mjd} == {61344, 61345}
    assert {:error, {:outside_coverage, :earth_orientation, _}} = Series.sample(s, utc(61346))

    assert {:ok, _, %{status: %{lod: :derived, lod_source: :observed}}} =
             Series.sample(s, utc(61345), :reject)

    assert :ok = Series.check_age(s, ~D[2026-12-02], 1)
    assert {:error, {:stale_earth_orientation, 2}} = Series.check_age(s, ~D[2026-12-03], 1)

    assert {:error, _} =
             Series.from_file(Path.join(@fixtures, "leap.txt"), %{
               "sha256" => String.duplicate("0", 64)
             })

    [first, second, third | _] = String.split(bytes("leap.txt"), "\n", trim: true)

    for lines <- [[first, first], [first, third], [second, first]] do
      assert {:error, {:nonconsecutive_mjd, 2}} = Series.parse(Enum.join(lines, "\n"))
    end
  end
end
