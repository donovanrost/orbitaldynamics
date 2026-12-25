defmodule Orbital.Astro.PinnedTimeTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Epoch, Frame, CentralBody, LeapSeconds}
  alias Orbital.Astro.{ReferenceData, EarthOrientation}
  alias EarthOrientation.{Series, Timeline}
  alias Orbital.Astro.Environment.{SolarGeometry, Atmosphere, MsisAtmosphere, AnalyticSun}
  @t 867_672_000.0

  setup do
    bytes =
      File.read!("../orbital_foundation/test/support/Leap_Second.dat")
      |> String.replace("28 June 2027", "1 January 2028")

    bytes = bytes <> "61587.0 1 7 2027 38\n"
    {:ok, input} = ReferenceData.ingest(:leap_second_dat, bytes, source: "Synthetic")
    {:ok, h} = ReferenceData.pin_leap_seconds(input, Orbital.Artifact.Encoding.sha256_hex(bytes))
    assert h.dataset == input.dataset

    assert {:error, :source_digest_mismatch} =
             ReferenceData.pin_leap_seconds(input, LeapSeconds.dataset().sha256)

    %{h: h}
  end

  test "a bundled NTP publication is pinned independently of its internal checksum" do
    {:ok, raw} = ReferenceData.bundled(:leap_seconds)
    assert {:ok, h} = ReferenceData.pin_leap_seconds(raw, raw.dataset.sha256)
    assert h.entries == LeapSeconds.table().entries

    assert {:error, :invalid_leap_publication} =
             ReferenceData.pin_leap_seconds(%{raw | value: nil}, raw.dataset.sha256)
  end

  test "both EOP formats preserve UT1−UTC across a relocated leap and reject a stale table", %{
    h: h
  } do
    for {file, format} <- [{"leap", :finals2000a}, {"c04", :eop_c04}] do
      bytes = File.read!("test/fixtures/earth_orientation/#{file}.txt")
      {:ok, original} = Series.parse(bytes, format: format, subdaily: [])

      shifted =
        Regex.replace(~r/^.*?(5775[1-6])\.00/m, bytes, fn _, mjd ->
          day = String.to_integer(mjd) + 3833
          d = Date.add(~D[1858-11-17], day)

          if format == :eop_c04,
            do: "2027 #{d.month} #{d.day} 0 #{day}.00",
            else: "27 #{d.month}#{String.pad_leading(to_string(d.day), 2)} #{day}.00"
        end)

      assert {:error, {:leap_table_eop_mismatch, 61587}} = Series.parse(shifted, format: format)
      assert {:ok, s} = Series.parse(shifted, format: format, leap_seconds: h, subdaily: [])
      refute s.provenance.beyond_leap_table_expiry
      assert s.provenance.leap_table.sha256 == h.dataset.sha256

      assert {:error, :unrepresentable_utc_leap_second} =
               Series.sample(s, Epoch.new!(@t + 37.5, :tai))

      for dt <- [-43200, -1, 0, 1, 43200] do
        utc = Epoch.new!(@t + dt, :utc)
        {:ok, p} = Series.parameters(s, utc, :allow)
        {:ok, old} = Series.parameters(original, Epoch.add(utc, -3833 * 86400), :allow)
        assert_in_delta p.supplied.ut1_utc_s, old.supplied.ut1_utc_s, 1.0e-12
      end

      utc = Epoch.new!(@t + 10, :utc)
      tai = Epoch.convert!(utc, :tai, leap_seconds: h)
      {:ok, tl} = Timeline.prepare(s, Epoch.add(utc, -1), Epoch.add(utc, 1))
      {:ok, r} = Timeline.rotation_at(tl, tai, Frame.gcrf())
      {:ok, r2} = Timeline.rotation_at(tl, utc, Frame.gcrf())
      assert r.tt == r2.tt and r.ut1 == r2.ut1
      assert r.tt == Epoch.convert!(utc, :tt, leap_seconds: h)
      refute r.tt == Epoch.convert!(utc, :tt)
      {:ok, p} = Series.parameters(s, tai, :allow)
      refute r.ut1 == Epoch.convert!(tai, :ut1, ut1_utc: p.supplied.ut1_utc_s)
    end
  end

  test "weather and geometric positions use the selected day and TDB instant", %{h: h} do
    {:ok, w} = ReferenceData.MsisWeather.constant(150, 150, 4)
    t = @t + 37.5

    for {opts, day} <- [{[], 182}, {[leap_seconds: h], 181}] do
      {:ok, p} =
        Atmosphere.prepare(
          MsisAtmosphere,
          [weather: w, body_frame: {:uniform_rotation, Epoch.new!(t, :tai), 0, 0}] ++ opts,
          Epoch.new!(t, :tai)
        )

      assert {:ok, %{inputs: {^day, _, _, _}}} = Atmosphere.stage(p, t, nil)
    end

    utc = Epoch.new!(@t, :utc)
    state = %{epoch: utc, frame: Frame.earth_inertial_j2000()}
    {:ok, p} = SolarGeometry.prepare([leap_seconds: h], CentralBody.earth(), state, @t + 100)
    {:ok, sun, _} = SolarGeometry.positions(p, @t, nil)

    assert sun ==
             AnalyticSun.position(
               p.sun,
               Epoch.to_seconds(Epoch.convert!(utc, :tdb, leap_seconds: h))
             )

    refute sun == AnalyticSun.position(p.sun, Epoch.to_seconds(Epoch.convert!(utc, :tdb)))
    assert {:error, :utc_span_crosses_leap_second} = SolarGeometry.validate_span(p, @t - 1, @t)
  end
end
