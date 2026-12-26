defmodule Orbital.Estimation.CarrierTest do
  use ExUnit.Case, async: true
  alias Orbital.Estimation.{Station, Tdm}
  alias Orbital.Estimation.Station.Frequency
  alias Orbital.Ccsds.Tdm.Segment
  alias Orbital.Astro.EarthOrientation.Timeline
  alias Orbital.Foundation.{Epoch, Frame, StateVector, SurfaceSite, CentralBody}

  @stations %{"A" => SurfaceSite.new!(:a, 0, 0), "B" => SurfaceSite.new!(:b, 1, 1)}
  @meta %{
    "TIME_SYSTEM" => "UTC",
    "PARTICIPANT_1" => "A",
    "PARTICIPANT_2" => "S",
    "PARTICIPANT_3" => "B",
    "PATH" => "1,2,3",
    "TURNAROUND_NUMERATOR" => 3,
    "TURNAROUND_DENOMINATOR" => 2,
    "INTEGRATION_INTERVAL" => 10,
    "INTEGRATION_REF" => "START",
    "FREQ_OFFSET" => 300.0
  }
  @time "2024-04-12T12:00:00"
  @earlier "2024-04-12T11:59:00"
  @tx {"TRANSMIT_FREQ_1", @earlier, 200}
  @rx {"RECEIVE_FREQ_3", @time, -1}
  @rate {"TRANSMIT_FREQ_RATE_1", @earlier, 0.5}
  defp read(rows, meta, opts \\ []) do
    Tdm.measurements(
      %Segment{metadata: meta, observations: rows},
      @stations,
      opts ++ [spacecraft: "S", noise: %{integrated_frequency: 0.1, range: 0.2}, scaling: :half]
    )
  end

  test "indexed carriers, sky offset, scaling, delay and tag windows" do
    for {ref, a, b} <- [{"START", 0, 10}, {"MIDDLE", -5, 5}, {"END", -10, 0}],
        tag <- ["RECEIVE", "TRANSMIT"] do
      meta =
        Map.merge(@meta, %{
          "INTEGRATION_REF" => ref,
          "TIMETAG_REF" => tag,
          "TRANSMIT_DELAY_1" => 0.001,
          "RECEIVE_DELAY_3" => 0.002
        })

      assert {:ok, [o, r]} =
               read([@rate, @rx, @tx, {"RANGE", @time, 1000}], meta, turnaround: {6, 4})

      assert o.kind == :integrated_frequency and o.observed == [299.0]
      assert o.transmitter == @stations["A"] and o.site == @stations["B"]
      assert o.tag == if(tag == "TRANSMIT", do: :transmit, else: :receive)
      assert_in_delta hd(r.observed), 1000 - 299_792.458 * 0.0015, 1.0e-12
      assert_in_delta hd(hd(o.covariance)), 0.01, 1.0e-16
      state = StateVector.new!({7000, 0, 0}, {0, 7, 0}, o.epoch, Frame.earth_inertial_j2000())

      ctx = %{
        central_body: CentralBody.earth(),
        state: state,
        frame_policy: Timeline.nominal(),
        time_options: []
      }

      assert {:ok, %{epochs: [s, e], units: [:hz]}} = Station.prepare(o, ctx)
      assert Epoch.diff(s, o.epoch) == a and Epoch.diff(e, o.epoch) == b
      assert Station.doppler_hz(hd(o.observed), 200, o.turnaround) == 1

      assert Station.doppler_hz(299, 200 + 0.5 * (60 + (a + b) / 2), o.turnaround) ==
               1 + 0.75 * (60 + (a + b) / 2)
    end
  end

  test "frequency declarations fail before observations escape" do
    for {rows, changes, why} <- [
          {[@tx, put_elem(@rx, 0, "RECEIVE_FREQ")], %{"MODE" => "SEQUENTIAL"},
           {:unsupported_observable, "RECEIVE_FREQ"}},
          {[@rx], %{}, :carrier_frequency_required},
          {[@tx, @rx], %{"INTEGRATION_INTERVAL" => nil}, :invalid_integration_interval},
          {[@tx, @rx], %{"INTEGRATION_REF" => nil}, :integration_reference_required},
          {[@tx, @rx], %{"FREQ_OFFSET" => 1}, :nonpositive_sky_frequency},
          {[@tx, @rx], %{"TURNAROUND_NUMERATOR" => nil}, :invalid_turnaround},
          {[@tx, @rx], %{"TURNAROUND_DENOMINATOR" => 0}, :invalid_turnaround},
          {[@tx, @rx], %{"TURNAROUND_NUMERATOR" => nil, "TURNAROUND_DENOMINATOR" => nil},
           :turnaround_required},
          {[@rx], %{"PATH" => "2,3"}, :unexpected_turnaround},
          {[@rx],
           %{"PATH" => "2,3", "TURNAROUND_NUMERATOR" => nil, "TURNAROUND_DENOMINATOR" => nil},
           :carrier_frequency_required},
          {[@tx, put_elem(@rx, 0, "RECEIVE_FREQ_1")], %{}, :wrong_receiver},
          {[put_elem(@tx, 0, "TRANSMIT_FREQ_2"), @rx], %{}, :wrong_transmitter},
          {[put_elem(@rate, 0, "TRANSMIT_FREQ_RATE_2"), @rx], %{}, :wrong_transmitter},
          {[@tx, @tx], %{}, :invalid_frequency_knots},
          {[@tx, @rate, @rate], %{}, :invalid_frequency_knots},
          {[@rate, put_elem(@tx, 1, @time)], %{}, :rate_before_frequency},
          {[{"ANGLE_1", @time, 0}], %{"TIMETAG_REF" => "TRANSMIT"}, :unsupported_transmit_tag}
        ],
        do: assert({:error, ^why} = read(rows, Map.merge(@meta, changes)))

    assert {:error, :conflicting_turnaround} = read([@tx, @rx], @meta, turnaround: {5, 4})
    assert {:error, :duplicate_frequency_profile} = read([@tx, @rx], @meta, uplink_hz: 100)

    assert {:error, :carrier_frequency_required} =
             read([{"RANGE", @time, 10}], @meta, ionosphere: %{uplink: {:stec, 10}})
  end

  test "standalone series, persistent slopes, steps, coverage and short integrals" do
    seg = %Segment{metadata: @meta, observations: [@tx, @rate]}
    assert {:ok, f} = Tdm.frequency_profile(seg, 1)
    assert {:ok, [%{uplink_hz: ^f}]} = read([@rx], @meta, frequency_profile: f)
    assert {:ok, {:stec, _}} = Tdm.stec(%{seg | observations: [{"STEC", @time, 2}]})
    t = Epoch.new!(800_000_000, :tai)
    t1 = Epoch.add(t, 1)
    t2 = Epoch.add(t, 2)
    {:ok, p} = Frequency.new([{t, 10}, {t1, 50}], [{t, 2}, {t2, -1}], stop: Epoch.add(t, 5))
    assert {:ok, cycles, _, _} = Frequency.integral(p, {t, 0}, {t2, 1}, 2)
    assert cycles == 11 + 51 + 51.5
    assert {:invalid, :outside_frequency_profile} = Frequency.sample(p, t, -0.001)
    assert {:invalid, :outside_frequency_profile} = Frequency.sample(p, t, 5.01)
    assert {:error, :nonpositive_carrier} = Frequency.new([{t, 10}, {t2, 20}], [{t, -6}])
    {:ok, q} = Frequency.new([{t, 10}], [{t, -6}])
    assert {:invalid, :nonpositive_carrier} = Frequency.sample(q, t, 2)
  end
end
