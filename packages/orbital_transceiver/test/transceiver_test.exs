defmodule Orbital.TransceiverTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Environment.FixedEnvironment, SphericalScene}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, SurfaceSite}
  alias Orbital.Link.{Antenna, Antenna.Mount, PassCapacity.Radio}

  alias Orbital.MissionAnalysis.{
    Evaluation,
    Request,
    Models.Loads,
    Models.Registry,
    Resource.Battery,
    Resource.DataStorage
  }

  alias Orbital.Transceiver.{Models.Transceiver, Discovery}

  @hardware %{
    "receive_frequency_hz" => 2.05e9,
    "transmit_frequency_hz" => 2.25e9,
    "receive_bandwidth_hz" => 500_000,
    "transmit_bandwidth_hz" => 500_000,
    "peak_gain_dbi" => 6,
    "hpbw_deg" => 80,
    "floor_dbi" => -20,
    "polarization_ratio" => 0.7,
    "steering_limit_deg" => 25,
    "maximum_residual_look_angle_deg" => 35,
    "idle_power_w" => 2,
    "receive_power_w" => 8,
    "transmit_power_w" => 20,
    "rf_power_w" => 5,
    "feeder_loss_db" => 1,
    "system_temperature_k" => 450
  }
  @mode %{
    "id" => "qpsk",
    "source" => "synthetic",
    "symbol_rates_sps" => [250_000],
    "roll_off" => 0.25,
    "net_bits_per_symbol" => 1,
    "implementation_loss_db" => 1,
    "modulation_loss_db" => 0,
    "threshold" => %{
      "basis" => "es_n0",
      "value_db" => 2,
      "target" => %{"metric" => "per", "probability" => 1.0e-5}
    }
  }
  @common %{
    "minimum_elevation_deg" => 10,
    "terminal_pointing_loss_db" => 1,
    "terminal_polarization_ratio" => 0.8,
    "required_margin_db" => 3,
    "attenuation_db" => [[10, 3], [30, 1], [90, 0.5]],
    "transmission" => @mode
  }
  @rx Map.merge(@common, %{"direction" => "receive", "terminal_eirp_dbw" => 11})
  @tx Map.merge(@common, %{
        "direction" => "transmit",
        "terminal_g_over_t_db_k" => -16,
        "from_storage" => true
      })

  defp request(p) do
    Request.new!(
      p["direction"],
      Transceiver,
      SurfaceSite.new!("site", 0, 0, minimum_elevation_deg: 0),
      activity_type: "service",
      starts_at_s: 0,
      ends_at_s: 60,
      duration_s: 10,
      time_scale: :tai,
      value: 1,
      parameters: p,
      resource_costs: %{}
    )
  end

  defp prepare(p, h \\ @hardware) do
    frame = Frame.new!(:analytic, :earth, :inertial)

    env =
      FixedEnvironment.new!(frame, Epoch.new!(0, :tai),
        sun_direction: {1, 0, 0},
        rotation_rate_rad_s: 0,
        rotation_angle_rad: 0,
        starts_at_s: -10,
        ends_at_s: 10
      )

    scene = SphericalScene.new!(CentralBody.earth(), frame, :tai, {FixedEnvironment, env})
    {:ok, s, _} = Transceiver.prepare(request(p), h, scene)
    s
  end

  defp sample(s, pos) do
    state =
      StateVector.new!(
        pos,
        {0, 0, 0},
        Epoch.new!(0, :tai),
        Frame.new!(:analytic, :earth, :inertial)
      )

    {:ok, e} = Transceiver.evaluate(state, nil, s)
    e
  end

  test "fixed clock in both directions agrees with independent linear power calculation" do
    rx = prepare(@rx)
    tx = prepare(@tx)

    rows =
      File.read!(Path.join(__DIR__, "fixtures/budget.csv"))
      |> String.split("\n", trim: true)
      |> tl()

    assert length(rows) == 21

    for row <- rows do
      [x, y, a, b, closure] = row |> String.split(",") |> Enum.map(&String.to_float/1)

      for {s, cn0} <- [{rx, a}, {tx, b}] do
        m = sample(s, {x, y, 0}).metrics
        assert_in_delta m["c_n0_db_hz"], cn0, 1.0e-9
        assert_in_delta m["link_margin_db"], cn0 - closure, 1.0e-9
      end
    end
  end

  test "zero atmosphere transmit agrees with the pass radio at boresight" do
    s = prepare(Map.delete(@tx, "attenuation_db"))

    radio =
      Radio.prepare(
        %{
          spacecraft: %{
            id: "tx",
            source: "test",
            spacecraft_id: "sat",
            pattern: s.pattern,
            polarization: 0.7
          },
          ground: %{
            id: "rx",
            source: "test",
            ground_station_id: "site",
            pattern: Antenna.isotropic(4),
            polarization: 0.8
          },
          frequency_hz: 2.25e9,
          transmit_power_w: 5,
          line_loss_db: 2,
          noise: {:fixed, 100},
          mode: @mode,
          allocated_bandwidth_hz: 500_000
        },
        %{
          "minimum_elevation_deg" => 10,
          "required_margin_db" => 3,
          "acquisition_s" => 0,
          "acquisition_source" => "test"
        }
      )

    axes = Mount.prepare({1, 0, 0, 0})

    {:ok, cn0} =
      Radio.sample(radio, %{
        range_km: 600,
        elevation_deg: 90,
        los: {0, 0, 1},
        spacecraft_axes: axes,
        ground_axes: axes,
        relative_tilt_deg: 90,
        tilt_source: "worst"
      })

    assert_in_delta sample(s, {6978.137, 0, 0}).metrics["c_n0_db_hz"], cn0, 1.0e-9
  end

  test "geometry, cone saturation, link closure and polarization nulls" do
    s = prepare(@rx)
    assert Registry.resolve!(Registry.models(), "transceiver") == Transceiver
    assert Evaluation.feasible?(sample(s, {6378.137 + s.max_range - 0.01, 0, 0}))
    refute Evaluation.feasible?(sample(s, {6378.137 + s.max_range + 0.01, 0, 0}))
    refute hd(sample(s, {6378.137, 3000, 0}).checks)["passed"]
    fixed = prepare(@rx, %{@hardware | "steering_limit_deg" => 0})
    pos = {6878.137, 700, 0}
    e = sample(fixed, pos)
    refute Enum.at(e.checks, 1)["passed"]
    assert Enum.at(sample(s, pos).checks, 1)["passed"]

    assert_in_delta e.metrics["residual_look_angle_deg"] -
                      sample(s, pos).metrics["residual_look_angle_deg"],
                    25,
                    1.0e-9

    null = prepare(%{@rx | "terminal_polarization_ratio" => -0.7})
    failed = sample(null, pos)
    refute Enum.at(failed.checks, 2)["passed"]
    assert failed.metrics["link_margin_db"] == :null
    assert Discovery.filter(null, nil).([], [{0, 1}]) == []
  end

  test "bus points at nadir and operating mode must match the requested direction" do
    s = prepare(@tx)
    frame = Frame.new!(:analytic, :earth, :inertial)
    state = StateVector.new!({6978, 0, 0}, {0, 7, 0}, Epoch.new!(0, :tai), frame)

    config = %{
      "body_to_payload_quaternion" => [1, 0, 0, 0],
      "roll_reference_inertial" => [0, 0, 1]
    }

    {:ok, pointing} = Orbital.Attitude.Law.resolve(Transceiver.pointing_law(s, config), state, s)
    {x, y, z} = Orbital.Foundation.Quaternion.rotate(pointing.quaternion, {0, 0, 1})
    assert_in_delta x, -1, 1.0e-12
    assert_in_delta y, 0, 1.0e-12
    assert_in_delta z, 0, 1.0e-12

    for {direction, status} <- [{"receive", :violated}, {"transmit", :supported}, {nil, :unknown}] do
      params = if direction, do: %{"transceiver_direction" => direction}, else: %{}
      {:ok, result} = Transceiver.activity_mode(%{"parameters" => params}, s)
      assert hd(result.checks).status == status
    end
  end

  test "reject malformed grids and clocks outside the allocation" do
    for grid <- [
          [],
          [[11, 1], [90, 0]],
          [[0, 1], [89, 0]],
          [[0, 2], [30, 1], [30, 1], [90, 0]],
          [[0, 0], [90, 1]]
        ] do
      assert_raise ArgumentError, fn -> prepare(%{@rx | "attenuation_db" => grid}) end
    end

    for clocks <- [[500_000], [200_000, 250_000]] do
      assert_raise ArgumentError, fn ->
        prepare(put_in(@rx, ["transmission", "symbol_rates_sps"], clocks))
      end
    end
  end

  test "random block enclosures retain every feasible sample" do
    :rand.seed(:exsss, {11, 33, 78})

    for p <- [@rx, @tx] do
      s = prepare(p)
      filter = Discovery.filter(s, nil)

      results =
        for _ <- 1..1000 do
          x = 6678 + 500 * :rand.uniform()
          y = 3000 * :rand.uniform()
          dz = 200 * :rand.uniform()
          keep = filter.([{{0, 1, {{x, y, dz}, dz, nil, nil, false}}}], [{0, 1}]) != []
          feasible = Evaluation.feasible?(sample(s, {x, y, 0}))
          assert keep or not feasible
          {keep, feasible}
        end

      assert {true, true} in results
      assert {false, false} in results
    end
  end

  test "bus and thermal increments, battery energy and recorder playback" do
    asset = %{id: "sat", capabilities: %{Transceiver => @hardware}}

    base = %{
      "power_load_w" => 10,
      "thermal_heat_w" => 10,
      "payload_power_as_heat" => true,
      "data_rate_bit_s" => 0
    }

    path = %{modes: %{"bus" => base}, activity_modes: %{"receive" => "bus", "transmit" => "bus"}}

    policy =
      Loads.bind(%{path_constraints: %{assets: %{"sat" => path}}}, [asset], [
        request(@rx),
        request(@tx)
      ])

    bound = policy.path_constraints.assets["sat"]
    assert bound.modes["bus"]["power_load_w"] == 12

    {:ok, b, _} =
      Battery.prepare(nil, nil, %{
        "capacity_wh" => 50,
        "initial_wh" => 40,
        "reserve_wh" => 0,
        "charge_efficiency" => 1,
        "discharge_efficiency" => 1,
        "phase_load_w" => %{"activity" => 0},
        "generation" => %{"kind" => "constant", "power_w" => 0}
      })

    {:ok, r, _} =
      DataStorage.prepare(nil, nil, %{
        "capacity_bit" => 3_000_000,
        "max_write_bit_s" => 250_000,
        "max_read_bit_s" => 250_000
      })

    Enum.reduce(
      [{"receive", 18, 2_500_000}, {"transmit", 30, 0}],
      DataStorage.initial(r),
      fn {dir, power, bits}, before ->
        mode = bound.modes[bound.activity_modes[dir]]
        assert mode["thermal_heat_w"] == power
        input = %{mode: %{"parameters" => mode}, epoch_s: 0, phase: "activity"}
        {:ok, state, _} = Battery.step(Battery.initial(b), input, 10, b)
        assert_in_delta state["energy_wh"], 40 - power / 360, 1.0e-10
        {:ok, state, _} = DataStorage.step(before, input, 10, r)
        assert state["stored_bit"] == bits
        state
      end
    )

    refute Map.has_key?(
             Transceiver.activity_parameters(
               request(%{@tx | "from_storage" => false}),
               @hardware
             ),
             "delivery_rate_bit_s"
           )
  end

  test "antenna tilt changes achieved margin on the same nadir profile" do
    base = prepare(@tx)
    tilted = prepare(@tx, Map.put(@hardware, "antenna_boresight_body", [1, 0, 1]))
    state = StateVector.new!({6978, 0, 0}, {0, 7, 0}, Epoch.new!(0, :tai), base.scene.frame)

    config = %{
      "body_to_payload_quaternion" => [1, 0, 0, 0],
      "roll_reference_inertial" => [0, 0, 1]
    }

    {:ok, k} = Orbital.Attitude.Law.resolve(Transceiver.pointing_law(base, config), state, base)
    point = Map.put(config, "quaternion_wxyz", Tuple.to_list(k.quaternion))
    {:ok, ideal} = Transceiver.evaluate(state, nil, tilted)
    {:ok, aligned} = Transceiver.evaluate_attitude(state, nil, base, point)
    {:ok, actual} = Transceiver.evaluate_attitude(state, nil, tilted, point)
    assert_in_delta ideal.metrics["link_margin_db"], aligned.metrics["link_margin_db"], 1.0e-10
    assert_in_delta actual.metrics["residual_look_angle_deg"], 20.0, 1.0e-10
    assert actual.metrics["link_margin_db"] < aligned.metrics["link_margin_db"]
  end
end
