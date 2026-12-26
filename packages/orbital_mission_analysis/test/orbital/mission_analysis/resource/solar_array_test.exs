defmodule Orbital.MissionAnalysis.Resource.SolarArrayTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, Vector3}
  alias Orbital.Astro.SphericalScene
  alias Orbital.Astro.Environment.FixedEnvironment
  alias Orbital.Foundation.Pointing
  alias Orbital.Foundation.Quaternion
  alias Orbital.MissionAnalysis.Resource.{Battery, Generation.SolarArray}

  defp frame, do: Frame.new!(:toy, :toy, :inertial)

  defp scene(provider \\ FixedEnvironment) do
    environment =
      FixedEnvironment.new!(frame(), Epoch.new!(0, :tai),
        starts_at_s: 0,
        ends_at_s: 4000,
        sun_direction: {1, 0, 0},
        rotation_rate_rad_s: 0,
        rotation_angle_rad: 0
      )

    SphericalScene.new!(
      CentralBody.new!(:toy, 1, equatorial_radius_km: 1),
      frame(),
      :tai,
      {provider, environment}
    )
  end

  defp config do
    %{
      "kind" => "solar_array",
      "shadow_model" => "cylindrical_point_sun",
      "solar_irradiance_w_m2" => 1000,
      "bus_efficiency" => 0.8,
      "panels" => [
        %{"id" => "panel", "area_m2" => 2, "efficiency" => 0.25, "normal_body" => [1, 0, 0]}
      ]
    }
  end

  defp input(position \\ {2, 0, 0}, q \\ {1, 0, 0, 0}, t \\ 0) do
    %{
      epoch_s: t,
      interval_start_s: t,
      interval_end_s: t,
      spacecraft_state: StateVector.new!(position, {0, 0, 0}, Epoch.new!(t, :tai), frame()),
      pointing: Pointing.new!(frame(), q),
      phase: "hold",
      mode: %{"name" => "standby", "parameters" => %{"power_load_w" => 100}}
    }
  end

  defp session(c \\ config(), context \\ scene()) do
    {:ok, session, _} = SolarArray.prepare(nil, context, c)
    session
  end

  test "panel projection, one-sidedness and electrical efficiencies have analytic outputs" do
    s = session()
    assert {:ok, watts, metrics} = SolarArray.evaluate(input(), s)
    assert_in_delta watts, 400, 1.0e-12
    assert metrics["spacecraft_sunlit"]

    assert {:ok, watts, _} =
             SolarArray.evaluate(input({2, 0, 0}, Quaternion.increment({0, 0, 60})), s)

    assert_in_delta watts, 200, 1.0e-10

    assert {:ok, watts, _} =
             SolarArray.evaluate(input({2, 0, 0}, Quaternion.increment({0, 0, 90})), s)

    assert abs(watts) < 1.0e-10

    assert {:ok, +0.0, _} =
             SolarArray.evaluate(input({2, 0, 0}, Quaternion.increment({0, 0, 180})), s)

    c = put_in(config(), ["panels", Access.at(0), "normal_body"], [0, 0, 1])

    assert {:ok, watts, _} =
             SolarArray.evaluate(input({2, 0, 0}, Quaternion.increment({0, 90, 0})), session(c))

    assert_in_delta watts, 400, 1.0e-10
  end

  defp rated_panel do
    %{
      "basis" => "cell",
      "reference_irradiance_w_m2" => 1367,
      "reference_temperature_k" => 301.15,
      "spectrum" => "AM0",
      "packing" => 0.8,
      "wiring" => 0.98,
      "mismatch" => 0.99,
      "gamma_pmp_per_k" => -0.002
    }
  end

  test "rated conversion separates packing, temperature, radiation, time losses and bus conversion" do
    c =
      put_in(config(), ["panels", Access.at(0), "rating"], rated_panel())
      |> Map.merge(%{
        "solar_array_temperature_k" => 321.15,
        "array_age_years" => 2,
        "life_losses" => %{
          "ultraviolet" => %{"annual_rate" => 0.1},
          "radiation" => %{"factor" => 0.9, "fluence_1mev_e_cm2" => 1.0e15}
        }
      })

    {:ok, session, assumptions} = SolarArray.prepare(nil, scene(), c)
    {:ok, watts, metrics} = SolarArray.evaluate(input(), session)
    assert_in_delta watts, 400 * 0.8 * 0.98 * 0.99 * 0.96 * 0.9 * 0.81, 1.0e-10
    assert hd(metrics["panels"])["unshadowed_incident_w"] == 2000
    factors = hd(assumptions["panel_ratings"])["factors"]
    assert_in_delta factors["ultraviolet"]["factor"], 0.81, 1.0e-12
    assert factors["contamination"]["rule"] == "not_applied"
  end

  test "assembly efficiency includes wiring and omits cell packing" do
    rating =
      rated_panel()
      |> Map.drop(~w(packing wiring))
      |> Map.merge(%{"basis" => "assembly", "included" => ["wiring"]})

    c =
      put_in(config(), ["panels", Access.at(0), "rating"], rating)
      |> Map.put("solar_array_temperature_k", 321.15)

    {:ok, watts, _} = SolarArray.evaluate(input(), session(c))
    assert_in_delta watts, 400 * 0.99 * 0.96, 1.0e-10
  end

  test "rating rejects overlapping loss categories and incomplete measurement conditions" do
    r = rated_panel()

    for {rating, study} <- [
          {Map.delete(r, "packing"), %{}},
          {Map.put(r, "basis", "assembly"), %{}},
          {r
           |> Map.delete("packing")
           |> Map.merge(%{"basis" => "assembly", "included" => ["wiring"]}), %{}},
          {r, %{"solar_array_temperature_k" => 1000}},
          {r, %{}},
          {Map.delete(r, "gamma_pmp_per_k"), %{"solar_array_temperature_k" => 300}},
          {r,
           %{
             "solar_array_temperature_k" => 300,
             "array_age_years" => 1,
             "life_losses" => %{"ultraviolet" => %{"factor" => 0.9, "annual_rate" => 0.1}}
           }},
          {r,
           %{
             "solar_array_temperature_k" => 300,
             "life_losses" => %{"radiation" => %{"factor" => 0.9}}
           }}
        ] do
      c = put_in(config(), ["panels", Access.at(0), "rating"], rating) |> Map.merge(study)
      assert_raise ArgumentError, fn -> session(c) end
    end
  end

  test "AZUR 3G30-Advanced 4x8 bare cell reproduces tabulated maximum power and NASA density" do
    area = 30.18e-4
    bol = 2.411 * 0.504
    gamma = -0.0067 / 2.411 + 0.00024 / 0.504

    rating =
      Map.merge(rated_panel(), %{
        "packing" => 1,
        "wiring" => 1,
        "mismatch" => 1,
        "gamma_pmp_per_k" => gamma
      })

    c =
      config()
      |> Map.merge(%{
        "solar_irradiance_w_m2" => 1367,
        "solar_array_temperature_k" => 301.15,
        "bus_efficiency" => 1
      })

    c =
      update_in(
        c,
        ["panels", Access.at(0)],
        &Map.merge(&1, %{
          "area_m2" => area,
          "efficiency" => bol / (1367 * area),
          "rating" => rating
        })
      )

    {:ok, watts, _} = SolarArray.evaluate(input(), session(c))
    assert_in_delta watts / area, 403, 1
    # Independently tabulated BOL and 1e15 electron efficiencies rounded to 0.1 percent.
    c =
      Map.put(c, "life_losses", %{
        "radiation" => %{"factor" => 26.2 / 29.5, "fluence_1mev_e_cm2" => 1.0e15}
      })

    {:ok, watts, _} = SolarArray.evaluate(input(), session(c))
    assert_in_delta watts, 2.230 * 0.484, 0.003

    {:ok, hot, _} =
      SolarArray.evaluate(input(), session(Map.put(c, "solar_array_temperature_k", 311.15)))

    assert_in_delta hot / watts, 1 + 10 * gamma, 1.0e-12
  end

  test "inverse square uses spacecraft range, and one range source is required" do
    g =
      config()
      |> Map.delete("solar_irradiance_w_m2")
      |> Map.put("irradiance", %{
        "kind" => "inverse_square",
        "reference_distance_km" => 50,
        "reference_irradiance_w_m2" => 1000
      })

    assert_raise ArgumentError, fn -> session(g) end
    {:ok, w, _} = SolarArray.evaluate(input(), session(Map.put(g, "solar_distance_km", 102)))
    assert_in_delta w, 100, 1.0e-12

    alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
    {:ok, d} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

    sc =
      SphericalScene.new!(
        CentralBody.earth(),
        Frame.earth_inertial_j2000(),
        :utc,
        {CachedEnvironment, d}
      )

    assert_raise ArgumentError, fn -> session(Map.put(g, "solar_distance_km", 102), sc) end
    epoch = Epoch.new!(d.coverage["starts_at_s"], :utc)
    {:ok, env} = CachedEnvironment.at(epoch, d)
    position = Vector3.scale(List.to_tuple(env.sun_direction), 7000)
    state = StateVector.new!(position, {0, 0, 0}, epoch, sc.frame)

    i = %{
      input()
      | spacecraft_state: state,
        epoch_s: Epoch.to_seconds(epoch),
        interval_start_s: Epoch.to_seconds(epoch),
        interval_end_s: Epoch.to_seconds(epoch),
        pointing: Pointing.new!(sc.frame, {1, 0, 0, 0})
    }

    g = put_in(g, ["irradiance", "reference_distance_km"], 149_597_870.7)
    {:ok, w, _} = SolarArray.evaluate(i, session(g, sc))
    range = Vector3.norm(Vector3.subtract(env.sun_position_km, position))
    assert_in_delta w, 400 * :math.pow(149_597_870.7 / range, 2) * hd(env.sun_direction), 1.0e-10
  end

  test "analytic solar ranges give the observed seasonal inverse-square swing" do
    alias Orbital.Astro.Environment.AnalyticSun

    for {utc, range} <- [
          {~U[2026-01-03 17:16:00Z], 147_099_894},
          {~U[2026-07-06 17:31:00Z], 152_087_774}
        ] do
      t = DateTime.diff(utc, ~U[2000-01-01 12:00:00Z]) + 69.184
      distance = Vector3.norm(AnalyticSun.position(%AnalyticSun{}, t))
      assert_in_delta distance, range, 15_000

      g =
        config()
        |> Map.delete("solar_irradiance_w_m2")
        |> Map.merge(%{
          "solar_distance_km" => distance,
          "irradiance" => %{
            "kind" => "inverse_square",
            "reference_distance_km" => 149_597_870.7,
            "reference_irradiance_w_m2" => 1361
          }
        })

      assert {:ok, w, _} = SolarArray.evaluate(input(), session(g))
      assert_in_delta w, 0.4 * 1361 * :math.pow(149_597_870.7 / (range - 2), 2), 0.12
    end
  end

  test "regulator caps the sum of panel terminal powers before bus conversion" do
    [panel] = config()["panels"]
    c = Map.put(config(), "panels", [panel, %{panel | "id" => "second"}])

    for {limit, expected} <- [{700, 560}, {0, 0}] do
      assert {:ok, watts, e} =
               SolarArray.evaluate(input(), session(Map.put(c, "max_array_input_w", limit)))

      assert watts == expected and e["bus_w"] == watts
      assert e["array_terminal_w"] == 1000 and e["array_clipped_w"] == 1000 - limit
      assert Enum.map(e["panels"], & &1["array_terminal_w"]) == [500, 500]
    end

    assert {:unknown, :solar_configuration_unknown} =
             SolarArray.evaluate(input(), session(Map.put(c, "max_array_input_w", :null)))
  end

  test "opposed panels remain single-sided and do not count a back face twice" do
    [p] = config()["panels"]
    c = %{config() | "panels" => [p, %{p | "id" => "rear", "normal_body" => [-1, 0, 0]}]}
    assert {:ok, watts, metrics} = SolarArray.evaluate(input(), session(c))
    assert_in_delta watts, 400, 1.0e-12
    assert Enum.map(metrics["panels"], & &1["generation_w"]) == [400.0, 0.0]
  end

  test "cylindrical shadow distinguishes umbra, near-limb and explicitly defined tangency" do
    s = session()

    for position <- [{-2, 0, 0}, {-2, 1 - 1.0e-7, 0}] do
      assert {:ok, +0.0, metrics} = SolarArray.evaluate(input(position), s)
      refute metrics["spacecraft_sunlit"]
      assert metrics["shadow_margin_km"] < 0
    end

    for position <- [{-2, 1 + 1.0e-7, 0}, {-2, 1, 0}, {2, 0, 0}] do
      assert {:ok, watts, metrics} = SolarArray.evaluate(input(position), s)
      assert watts == 400
      assert metrics["spacecraft_sunlit"]
    end
  end

  test "shadow entry and exit agree with independent circular-orbit contact angles" do
    # A radius-2 circle around a radius-1 sphere and Sun along +X has
    # contacts pi +/- asin(1/2), or t=50 and70 for a 120-second period.
    s = session()

    for {t, expected} <- [{49.9999, true}, {50.0001, false}, {69.9999, false}, {70.0001, true}] do
      theta = 2 * :math.pi() * t / 120

      assert {:ok, _, m} =
               SolarArray.evaluate(
                 input({2 * :math.cos(theta), 2 * :math.sin(theta), 0}, {1, 0, 0, 0}, t),
                 s
               )

      assert m["spacecraft_sunlit"] == expected
    end
  end

  test "seeded shadow cases match a separate forward ray-sphere intersection calculation" do
    :rand.seed(:exsss, {711, 903, 112})
    s = session()

    for _ <- 1..128 do
      r = {6 * :rand.uniform() - 3, 6 * :rand.uniform() - 3, 6 * :rand.uniform() - 3}

      if Vector3.norm(r) > 1.01 do
        # Ray from spacecraft toward Sun: |r + t*[1,0,0]|² =1.
        {x, _, _} = r
        b = 2 * x
        c = Vector3.dot(r, r) - 1
        disc = b * b - 4 * c
        hit = disc > 0 and ((-b - :math.sqrt(disc)) / 2 > 0 or (-b + :math.sqrt(disc)) / 2 > 0)
        assert {:ok, _, m} = SolarArray.evaluate(input(r), s)
        assert m["spacecraft_sunlit"] == not hit
      end
    end
  end

  test "missing environment, finite coverage and unknown panel inputs cannot become zero charging" do
    assert {:unknown, :solar_environment_missing} =
             SolarArray.evaluate(input(), session(config(), nil))

    assert {:unknown, :solar_environment_outside_coverage} =
             SolarArray.evaluate(input({2, 0, 0}, {1, 0, 0, 0}, 4001), session())

    assert {:unknown, :solar_environment_outside_coverage} =
             SolarArray.evaluate(%{input() | interval_end_s: 4001}, session())

    for c <- [
          Map.put(config(), "solar_irradiance_w_m2", :null),
          Map.put(config(), "bus_efficiency", :null),
          put_in(config(), ["panels", Access.at(0), "normal_body"], :null),
          put_in(config(), ["panels", Access.at(0), "area_m2"], :null)
        ] do
      assert {:unknown, :solar_configuration_unknown} = SolarArray.evaluate(input(), session(c))
    end

    assert {:error, :solar_pointing_frame_mismatch} =
             SolarArray.evaluate(
               %{input() | pointing: Pointing.new!(Frame.earth_inertial_j2000(), {1, 0, 0, 0})},
               session()
             )
  end

  defmodule Down do
    def at(_, _), do: {:error, :solar_source_down}
    def describe(_), do: %{"coverage" => %{"starts_at_s" => 0, "ends_at_s" => 4000}}
  end

  test "provider failure remains an analysis error and bad array configuration is rejected" do
    assert {:error, :solar_source_down} =
             SolarArray.evaluate(input(), session(config(), scene(Down)))

    assert_raise ArgumentError, fn ->
      session(put_in(config(), ["panels", Access.at(0), "efficiency"], 1.1))
    end

    assert_raise ArgumentError, fn ->
      session(put_in(config(), ["panels", Access.at(0), "normal_body"], [0, 0, 0]))
    end
  end

  defp battery_config do
    %{
      "initial_wh" => 10,
      "capacity_wh" => 1000,
      "reserve_wh" => 0,
      "charge_efficiency" => 0.9,
      "discharge_efficiency" => 0.8,
      "phase_load_w" => %{"hold" => 0},
      "generation" => config()
    }
  end

  test "solar bus conversion and battery charge conversion apply once each" do
    {:ok, b, _} = Battery.prepare(nil, scene(), battery_config())
    assert {:ok, next, result} = Battery.step(Battery.initial(b), input(), 3600, b)
    assert_in_delta result.metrics["generation_w"], 400, 1.0e-12
    assert_in_delta result.metrics["battery_power_w"], 270, 1.0e-12
    assert_in_delta next["energy_wh"], 280, 1.0e-10
  end

  defmodule Custom do
    @behaviour Orbital.MissionAnalysis.Resource.Generation
    def id, do: "test.solar_array.1"

    def prepare(_, _, c) do
      token = make_ref()
      send(self(), {:source_prepared, token})
      {:ok, %{token: token, config: c}, Map.get(c, "assumptions", %{})}
    end

    def boundaries(_), do: [10]

    def evaluate(input, s) do
      send(self(), {:source_evaluated, s.token, input.phase})

      case s.config["status"] do
        "unknown" -> {:unknown, :source_unknown}
        "error" -> {:error, :source_down}
        _ -> {:ok, 200, %{"source" => "custom"}}
      end
    end
  end

  test "trusted generation providers capture opaque sessions once and validate assumptions" do
    {:ok, b, _} = Battery.prepare_with_generation(nil, nil, battery_config(), {Custom, %{}})
    assert_receive {:source_prepared, token}
    assert Battery.boundaries(b) == [10]
    assert {:ok, next, _} = Battery.step(Battery.initial(b), input(), 1, b)
    assert {:ok, _, _} = Battery.step(next, input(), 1, b)
    assert_receive {:source_evaluated, ^token, "hold"}
    assert_receive {:source_evaluated, ^token, "hold"}
    refute_receive {:source_prepared, _}

    for assumptions <- [nil, [], %{"bad" => make_ref()}] do
      assert_raise ArgumentError, fn ->
        Battery.prepare_with_generation(
          nil,
          nil,
          battery_config(),
          {Custom, %{"assumptions" => assumptions}}
        )
      end
    end

    {:ok, b, _} =
      Battery.prepare_with_generation(
        nil,
        nil,
        battery_config(),
        {Custom, %{"status" => "error"}}
      )

    assert {:error, :source_down} = Battery.step(Battery.initial(b), input(), 1, b)

    {:ok, b, _} =
      Battery.prepare_with_generation(
        nil,
        nil,
        battery_config(),
        {Custom, %{"status" => "unknown"}}
      )

    assert {:ok, _, result} = Battery.step(Battery.initial(b), input(), 1, b)
    assert Orbital.MissionAnalysis.Path.Result.status(result) == "unknown"
  end

  test "solar direction is an explicit scene input rather than a fixed inertial axis" do
    original = scene()

    context = %{
      original
      | environment_config: %{original.environment_config | sun_direction: {0, 1, 0}}
    }

    s = session(config(), context)
    q = Quaternion.increment({0, 0, 90})
    assert {:ok, watts, m} = SolarArray.evaluate(input({0, 2, 0}, q), s)
    assert_in_delta watts, 400, 1.0e-10
    assert m["sun_direction_inertial"] == [0.0, 1.0, 0.0]
    assert {:ok, watts, m} = SolarArray.evaluate(input({0, -2, 0}, q), s)
    assert watts == 0
    refute m["spacecraft_sunlit"]
  end

  defp finite_config do
    Map.merge(config(), %{
      "shadow_model" => "finite_sun",
      "solar_radius_km" => 1,
      "solar_distance_km" => 100,
      "event_search" => %{
        "max_check_step_s" => 0.1,
        "time_tolerance_s" => 0.00001,
        "max_iterations" => 64,
        "max_evaluations" => 10000
      }
    })
  end

  test "ephemeris chord bounds enclose geocentric, spacecraft and solar-limb directions" do
    :rand.seed(:exsss, {47, 91, 135})
    radius = 150_000_000.0
    far = 7500.0
    solar_radius = 696_000.0
    base = session(finite_config())

    for max_angle <- [1.0, 30.0], _ <- 1..180 do
      normal = random_unit()
      direction = random_unit()
      tangent = unit(Vector3.cross(direction, random_unit()))
      angle = max_angle * :rand.uniform() * :math.pi() / 180
      first = Vector3.scale(direction, radius)

      last =
        Vector3.add(
          Vector3.scale(direction, radius * :math.cos(angle)),
          Vector3.scale(tangent, radius * :math.sin(angle))
        )

      chord = Vector3.subtract(last, first)
      u = :rand.uniform()
      sun = Vector3.add(first, Vector3.scale(chord, u))
      position = Vector3.scale(random_unit(), far * :rand.uniform())
      ray = Vector3.subtract(sun, position)

      model = %{
        base
        | panels: [%{hd(base.panels) | normal: normal}],
          range_bounds:
            {radius - Vector3.norm(chord), max(Vector3.norm(first), Vector3.norm(last))},
          solar_radius: solar_radius
      }

      bound = SolarArray.fixed_pose_bound(model, [1, 0, 0, 0], first, last, far)
      [%{"minimum_cosine" => lower}] = bound["panels"]

      # The array is one-sided. A back-facing panel has zero projected area.
      for sample <- [first, sun, last], actual <- [sample, Vector3.subtract(sample, position)] do
        assert lower <= max(0, Vector3.dot(normal, unit(actual)))
      end

      {axis, error, _} = SolarArray.shadow_envelope(model, first, last, far)
      disc_ray = unit(Vector3.add(ray, Vector3.scale(random_unit(), solar_radius)))
      assert far * Vector3.norm(Vector3.subtract(disc_ray, axis)) <= error
    end
  end

  defp random_unit do
    z = 2 * :rand.uniform() - 1
    theta = 2 * :math.pi() * :rand.uniform()
    xy = :math.sqrt(1 - z * z)
    {xy * :math.cos(theta), xy * :math.sin(theta), z}
  end

  defp unit(v), do: Vector3.scale(v, 1 / Vector3.norm(v))

  test "motion-ball and fixed-array lower bounds enclose sampled power across eclipse geometries" do
    # With a unit body and orbital radius 2, the cylindrical grazing beta is 30 degrees.
    for {geometry, count} <- [{finite_config(), 32}, {config(), 8}],
        inverse_square <- [true, false] do
      panels =
        for i <- 1..count do
          normal = Enum.at([[1, 0, 0], [-1, 0, 0], [1.0e-12, 1, 0]], rem(i, 3))
          %{"id" => "p-#{i}", "area_m2" => 2, "efficiency" => 0.25, "normal_body" => normal}
        end

      geometry = Map.merge(geometry, %{"panels" => panels, "max_array_input_w" => 800})

      geometry =
        if inverse_square do
          geometry
          |> Map.delete("solar_irradiance_w_m2")
          |> Map.merge(%{
            "solar_distance_km" => 100,
            "irradiance" => %{
              "kind" => "inverse_square",
              "reference_distance_km" => 100,
              "reference_irradiance_w_m2" => 1000
            }
          })
        else
          geometry
        end

      model = session(geometry)
      # The fixed provider supplies an exact Sun direction. Supply the
      # corresponding geocentric distance envelope used by the bound.
      model = %{model | range_bounds: {100, 100}}
      first = {100, 0, 0}
      envelope = SolarArray.shadow_envelope(model, first, first, 2.1)

      for beta <- [0, 29.9, 30.1, 85],
          q <- [[1, 0, 0, 0], Tuple.to_list(Quaternion.increment({0, 0, 89.99}))] do
        bound = SolarArray.fixed_pose_bound(model, q, first, first, 2.1)
        angle = beta * :math.pi() / 180

        position = fn u ->
          {2 * :math.cos(u) * :math.cos(angle), 2 * :math.sin(u),
           2 * :math.cos(u) * :math.sin(angle)}
        end

        classifications =
          for i <- 0..71 do
            u = i * :math.pi() / 36
            lit = SolarArray.fully_lit?({position.(u), 0.09}, envelope)

            for offset <- [-0.04, 0, 0.04] do
              {:ok, watts, metrics} = SolarArray.evaluate(input(position.(u + offset), q), model)

              if lit do
                assert metrics["visible_fraction"] == 1
                assert watts >= bound["minimum_lit_generation_w"]
              end
            end

            lit
          end

        assert Enum.any?(classifications)
        if beta == 0, do: assert(false in classifications)
      end
    end
  end

  test "thermal and electrical models share the finite solar disc including partial eclipse" do
    alias Orbital.MissionAnalysis.Resource.Thermal

    solar =
      Map.take(finite_config(), ~w(shadow_model solar_radius_km solar_distance_km event_search))
      |> Map.merge(%{
        "irradiance_w_m2" => 1000,
        "surfaces" => [%{"normal_body" => [1, 0, 0], "area_m2" => 2, "absorptivity" => 0.2}]
      })

    cfg = %{
      "initial_temperature_k" => 300,
      "heat_capacity_j_k" => 100,
      "sink_temperature_k" => 300,
      "conductance_w_k" => 0,
      "minimum_temperature_k" => 200,
      "maximum_temperature_k" => 400,
      "phase_heat_w" => %{"hold" => 0},
      "solar_absorption" => solar
    }

    {:ok, node, _} = Thermal.prepare(nil, scene(), cfg)
    array = session(finite_config())

    for position <- [{2, 0, 0}, {-2, 0, 0}, {-2, 1.02, 0}] do
      sample =
        put_in(input(position), [:mode, "parameters"], %{
          "thermal_heat_w" => 0,
          "thermal_rejection_w_k" => 0
        })

      {:ok, power, e} = SolarArray.evaluate(sample, array)
      {:ok, _, result} = Thermal.step(Thermal.initial(node), sample, 1, node)
      assert result.metrics["visible_fraction"] == e["visible_fraction"]
      assert result.metrics["occultation_regime"] == e["occultation_regime"]
      assert_in_delta result.metrics["absorbed_solar_w"], power, 1.0e-10
    end
  end

  test "offsets, hard stops, eclipse tracking and bus projection use the achieved angle" do
    joint = %{
      "axis_body" => [0, 0, 1],
      "min_deg" => -60,
      "max_deg" => 60,
      "max_rate_deg_s" => 10,
      "max_accel_deg_s2" => 5,
      "initial_deg" => 0,
      "park_deg" => -10
    }

    panel = ["panels", Access.at(0)]
    config = put_in(finite_config(), panel ++ ["drive"], %{"joints" => [joint]})

    s =
      session(
        Map.put(config, "array_commands", %{"panel" => %{"kind" => "track", "offset_deg" => [90]}})
      )

    assert {:unknown, :missing_array_history} = SolarArray.evaluate(input(), s)
    assert_raise ArgumentError, fn -> SolarArray.fixed_pose_bound(s, nil, nil, nil, nil) end
    state = SolarArray.Drive.initial(s.drives)
    sample = fn pos, arrays -> Map.merge(input(pos), %{arrays: arrays, duration_s: 30.0}) end
    assert {:ok, +0.0, e} = SolarArray.evaluate(sample.({-2, 0, 0}, state), s)
    assert e["arrays"]["panel"]["cosine_loss"] == :null
    assert e["arrays"]["panel"]["angles_deg"] == [60]
    assert e["arrays"]["panel"]["travel_s"] == 30
    assert e["arrays"]["panel"]["commanded_s"] == 30
    assert {:ok, lit, _} = SolarArray.evaluate(sample.({2, 0, 0}, e["arrays"]), s)
    assert_in_delta lit, 200, 1.0e-10

    x =
      sample.({-2, 1.02, 0}, e["arrays"])
      |> put_in([:mode, "parameters", "array_commands"], %{
        "panel" => %{"kind" => "fixed", "angles_deg" => [20]}
      })

    assert {:ok, partial, obs} = SolarArray.evaluate(x, s)
    [p] = obs["panels"]
    assert p["drive"]["angles_deg"] == [20]
    assert obs["occultation_regime"] == "penumbra"
    [u, v, _] = obs["sun_direction_inertial"]
    c = u * :math.cos(:math.pi() / 9) + v * :math.sin(:math.pi() / 9)
    assert_in_delta partial, 400 * c * obs["visible_fraction"], 1.0e-10

    assert_raise ArgumentError, fn ->
      session(
        Map.put(config, "array_commands", %{"panel" => %{"kind" => "fixed", "angles_deg" => [61]}})
      )
    end
  end

  test "thermal linking compares both ray definitions and the complete scene" do
    alias Orbital.MissionAnalysis.Resource.Thermal
    source = session()

    light =
      Map.take(source, ~w(scene shadow_model solar_distance solar_radius reference_distance)a)

    solar = Map.put(source, :drives, %{"panel" => %{joints: []}})
    models = [%{module: Battery, session: %{generation_session: solar}}]

    for mismatch <- [
          %{light | reference_distance: 123.0},
          %{light | scene: %{light.scene | environment_config: %{}}}
        ] do
      model = %{
        session: %{
          scene: light.scene,
          illumination: mismatch,
          surfaces: [{{:array, "panel", 1}, 1.0}]
        }
      }

      assert_raise ArgumentError, ~r/identical deterministic solar rays/, fn ->
        Thermal.link(model, models)
      end
    end
  end

  test "finite-Sun power distinguishes full sunlight, penumbra and umbra" do
    s = session(finite_config())
    assert {:ok, lit, m} = SolarArray.evaluate(input(), s)
    assert_in_delta lit, 400, 1.0e-10
    assert m["visible_fraction"] == 1
    assert {:ok, +0.0, m} = SolarArray.evaluate(input({-2, 0, 0}), s)
    assert m["occultation_regime"] == "umbra"
    assert m["visible_fraction"] == 0
    assert {:ok, partial, m} = SolarArray.evaluate(input({-2, 1.02, 0}), s)
    assert m["occultation_regime"] == "penumbra"
    assert m["visible_fraction"] > 0 and m["visible_fraction"] < 1
    assert partial > 0 and partial < lit
  end

  test "finite-Sun contacts use the supplied runtime source, return brackets and fail closed on gaps/budget" do
    alias Orbital.Events.EventSearch.Source

    source =
      Source.new!(
        fn t ->
          {:ok,
           StateVector.new!(
             {2 * :math.cos(t), 2 * :math.sin(t), 0},
             {-2 * :math.sin(t), 2 * :math.cos(t), 0},
             Epoch.new!(t, :tai),
             frame()
           )}
        end,
        Epoch.new!(0, :tai),
        Epoch.new!(2 * :math.pi(), :tai),
        frame(),
        %{"evaluation" => "analytic_circle"}
      )

    s = session(finite_config())
    alias Orbital.MissionAnalysis.Resource.Thermal
    assert {:ok, boundaries, report} = SolarArray.search_boundaries(s, source)
    assert {:ok, ^boundaries, _} = Thermal.search_boundaries(%{illumination: s}, source)
    point = %{s | shadow_model: "cylindrical_point_sun"}
    assert {:ok, edges, crossings} = Thermal.search_boundaries(%{illumination: point}, source)
    events = Enum.flat_map(crossings["results"], & &1["events"])
    assert length(events) == 2
    assert Enum.all?(events, &(&1["epoch_s"] in edges))

    for {event, angle} <- Enum.zip(events, [5 * :math.pi() / 6, 7 * :math.pi() / 6]) do
      assert_in_delta event["epoch_s"], angle, 1.0e-5
    end

    contacts = Enum.flat_map(report["results"], & &1["events"])
    assert length(contacts) == 4
    assert Enum.all?(contacts, &(&1["bracket_width_s"] <= 0.00001))
    assert Enum.all?(contacts, &(&1["epoch_s"] in boundaries))
    assert report["source"]["provenance"]["evaluation"] == "analytic_circle"

    gap = %{source | sampler: fn _ -> {:unknown, :missing_state} end}
    assert {:unknown, %{"status" => "unknown"}} = SolarArray.search_boundaries(s, gap)
    context = scene()
    context = %{context | environment_config: %{context.environment_config | ends_at_s: 1}}
    short_environment = session(finite_config(), context)

    assert {:unknown, %{"status" => "unknown"}} =
             SolarArray.search_boundaries(short_environment, source)

    small_budget = session(put_in(finite_config(), ["event_search", "max_evaluations"], 2))
    assert {:error, _} = SolarArray.search_boundaries(small_budget, source)
  end
end
