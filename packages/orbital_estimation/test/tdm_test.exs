defmodule Orbital.Estimation.TdmTest do
  use ExUnit.Case, async: true
  alias Orbital.Estimation.{Station, Tdm}
  alias Orbital.Ccsds.Tdm, as: Codec
  alias Orbital.Foundation.{CentralBody, Frame, StateVector, SurfaceSite}
  alias Orbital.Astro.EarthOrientation.Timeline

  @opts [
    noise: %{
      range: 0.003,
      integrated_rate: 0.0001,
      range_rate: 0.001,
      azel: [0.1, 0.2],
      radec: 0.01
    },
    scaling: :half
  ]
  defp segments(name) do
    bytes = File.read!("../orbital_ccsds/test/fixtures/tdm/#{name}.kvn")
    # Correct the published transcription errors documented with the codec fixtures.
    bytes =
      case name do
        "e16" ->
          String.replace(
            bytes,
            "CREATION_DATE = 2012-10-30T20:00",
            "CREATION_DATE = 2012-10-30T20:00:00"
          )

        "e17" ->
          bytes
          |> String.replace("EPHEMERIS_NAME =", "EPHEMERIS_NAME_2 =")
          |> String.replace(
            "2011-05-11T10:26:33.7008      2.986",
            "2011-05-11T10:26:33.9686      2.986"
          )

        _ ->
          bytes
      end

    {:ok, msg} = Codec.decode(bytes)
    {:ok, bytes} = Codec.encode(msg)
    {:ok, decoded} = Codec.decode(bytes)
    decoded.segments
  end

  defp import_segment(seg, sc, name, opts \\ @opts),
    do: Tdm.measurements(seg, %{name => SurfaceSite.new!(name, 30, 20)}, [spacecraft: sc] ++ opts)

  defp prepare(o) do
    st = StateVector.new!({7000, 0, 0}, {0, 7, 0}, o.epoch, Frame.earth_inertial_j2000())

    Station.prepare(o, %{
      state: st,
      central_body: CentralBody.earth(),
      frame_policy: Timeline.nominal(),
      time_options: []
    })
  end

  test "import preserves the exact motion site" do
    [seg] = segments("e17")
    site = Orbital.Astro.StationMotion.Site.new!("CAMRA", {5000, 1000, 3800})

    assert {:ok, [%Station{site: ^site} | _]} =
             Tdm.measurements(seg, %{"CAMRA" => site}, [spacecraft: "CRYOSAT"] ++ @opts)
  end

  test "blue-book observations, corrections, scaling, angular noise and references" do
    [seg] = segments("e17")
    {:ok, [r, a | _] = all} = import_segment(seg, "CRYOSAT", "CAMRA")
    assert length(all) == 6
    assert {:ok, _} = prepare(r)
    assert_in_delta hd(r.observed), 2808.2696 - 1.48, 1.0e-12
    assert_in_delta hd(a.observed), 191.40208435 * :math.pi() / 180, 1.0e-15
    assert_in_delta hd(hd(a.covariance)), (0.1 * :math.pi() / 180) ** 2, 1.0e-18
    [x, az] = segments("e08")
    assert {:error, {:unsupported_angle_type, :xsye}} = import_segment(x, "SAT", "HBSTK")
    {:ok, [modulus, rate | _]} = import_segment(az, "SAT", "WHM1")
    assert modulus.modulus == 1.0e7
    assert rate.kind == :integrated_rate
    assert {:ok, %{epochs: [_, _]}} = prepare(rate)
    [seg | _] = segments("e16")
    {:ok, [r | _]} = import_segment(seg, "TRACK NUMBER 001", "TFRM")
    assert r.kind == :radec
    assert {:ok, _} = prepare(r)
    [seg | _] = segments("e09")
    assert {:error, :unsupported_transmit_tag} = import_segment(seg, "SAT", "STA")
  end

  test "equipment delay and second or RU scaling are applied once to observations and covariance" do
    [seg] = segments("e17")
    [row | _] = seg.observations

    seg = %{
      seg
      | observations: [row],
        metadata:
          Map.merge(seg.metadata, %{
            "RANGE_UNITS" => "s",
            "TRANSMIT_DELAY_1" => 0.001,
            "RECEIVE_DELAY_1" => 0.002,
            "RECEIVE_DELAY_2" => 0.003,
            "TRANSMIT_DELAY_2" => 0.004,
            "CORRECTIONS_APPLIED" => "YES"
          })
    }

    {:ok, [m]} = import_segment(seg, "CRYOSAT", "CAMRA")
    assert_in_delta hd(m.observed), (elem(row, 2) - 0.005) * 299_792.458, 1.0e-6
    assert_in_delta hd(hd(m.covariance)), (0.003 * 299_792.458) ** 2, 1.0e-8
    ru = put_in(seg.metadata["RANGE_UNITS"], "RU")
    assert {:error, :ru_conversion_required} = import_segment(ru, "CRYOSAT", "CAMRA")
    assert {:ok, [_]} = import_segment(ru, "CRYOSAT", "CAMRA", [km_per_ru: 0.1] ++ @opts)

    assert {:error, :two_way_scaling_required} =
             import_segment(seg, "CRYOSAT", "CAMRA", Keyword.delete(@opts, :scaling))

    assert {:error, {:noise_required, :range}} =
             import_segment(seg, "CRYOSAT", "CAMRA", Keyword.delete(@opts, :noise))
  end

  test "unsupported tracking data fail explicitly" do
    [seg] = segments("e17")

    for key <-
          ~w(RECEIVE_FREQ TRANSMIT_FREQ_1 TRANSMIT_FREQ_RATE_1 DOPPLER_COUNT RECEIVE_PHASE_CT_1 STEC DOR VLBI_DELAY) do
      assert {:error, {:unsupported_observable, ^key}} =
               import_segment(
                 %{seg | observations: [{key, "2011-05-12T00:00:00", 0}]},
                 "CRYOSAT",
                 "CAMRA"
               )
    end

    for {key, v, err} <- [
          {"MODE", "SINGLE_DIFF", {:unsupported_mode, :single_diff}},
          {"PATH", "1,2,3", {:unsupported_path, [1, 2, 3]}},
          {"CORRECTION_ABERRATION_YEARLY", 1.0,
           {:unsupported_correction, "CORRECTION_ABERRATION_YEARLY"}}
        ] do
      assert {:error, ^err} = import_segment(put_in(seg.metadata[key], v), "CRYOSAT", "CAMRA")
    end

    assert {:error, {:unknown_participant, "CRYOSAT"}} = import_segment(seg, "other", "CAMRA")
    assert {:error, {:unknown_participant, "CAMRA"}} = import_segment(seg, "CRYOSAT", "other")
    only = Enum.filter(seg.observations, &(elem(&1, 0) == "ANGLE_1"))

    assert {:error, :unpaired_angle} =
             import_segment(%{seg | observations: only}, "CRYOSAT", "CAMRA")
  end

  test "standalone media and inline calibration series retain their UTC sampling epochs" do
    [media | _] = segments("e13")
    {:ok, atm} = Tdm.atmosphere(media)
    [{_, text, _} | _] = media.observations
    {:ok, t} = Codec.to_epoch(media, text)
    site = SurfaceSite.new!(:test, 35, -120)
    {:ok, a} = Station.Atmosphere.prepare(atm, site, t, [])
    assert_in_delta elem(a.dry_delay, 0), 2.0526, 1.0e-12
    assert_in_delta elem(a.wet_delay, 0), 0.1139, 1.0e-12
    [seg] = segments("e17")
    [{_, tag, _} | _] = seg.observations
    row = {"RANGE", tag, 100.0}
    seg = %{seg | observations: [{"PRESSURE", tag, 1000.0}, row]}
    {:ok, [o]} = import_segment(seg, "CRYOSAT", "CAMRA")
    assert {:ok, _} = prepare(o)
  end

  test "integration alignment, angle and Doppler corrections are explicit" do
    [_, seg] = segments("e08")

    seg = %{
      seg
      | metadata:
          Map.merge(seg.metadata, %{
            "CORRECTIONS_APPLIED" => "NO",
            "CORRECTION_DOPPLER" => 0.002,
            "CORRECTION_ANGLE_1" => 1,
            "CORRECTION_ANGLE_2" => -2
          })
    }

    {:ok, [_r, rate, angles | _]} = import_segment(seg, "SAT", "WHM1")
    assert_in_delta hd(rate.observed), -0.885640091 + 0.002, 1.0e-12
    assert_in_delta hd(angles.observed), (99.53204250 + 1) * :math.pi() / 180, 1.0e-14
    assert_in_delta List.last(angles.observed), (1.26724167 - 2) * :math.pi() / 180, 1.0e-14
    no_ref = %{seg | metadata: Map.delete(seg.metadata, "INTEGRATION_REF")}
    assert {:error, :integration_reference_required} = import_segment(no_ref, "SAT", "WHM1")
    assert {:ok, _} = import_segment(no_ref, "SAT", "WHM1", [integration_ref: :middle] ++ @opts)
  end

  test "angle preparation is independent of pressure-series coverage" do
    for {file, sc, station} <- [{"e17", "CRYOSAT", "CAMRA"}, {"e16", "TRACK NUMBER 001", "TFRM"}] do
      [seg | _] = segments(file)
      [first, second | _] = Enum.filter(seg.observations, fn {key, _, _} -> key == "ANGLE_1" end)
      pressure = {"PRESSURE", elem(second, 1), 1000.0}

      angles =
        Enum.filter(seg.observations, fn {key, t, _} ->
          key in ["ANGLE_1", "ANGLE_2"] and t == elem(first, 1)
        end)

      {:ok, [o]} =
        import_segment(
          %{seg | observations: [pressure | angles]},
          sc,
          station,
          [refraction: true] ++ @opts
        )

      assert {:ok, _} = prepare(o)
    end
  end
end
