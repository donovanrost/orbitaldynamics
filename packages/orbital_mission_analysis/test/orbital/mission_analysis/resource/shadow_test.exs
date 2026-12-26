defmodule Orbital.MissionAnalysis.Resource.ShadowTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray
  alias SolarArray.Electrical
  alias SolarArray.Shadow

  @cell %{
    "reference_k" => 301,
    "reference_w_m2" => 1361,
    "min_k" => 190,
    "max_k" => 405,
    "max_w_m2" => 1700,
    "il_a" => 0.53,
    "voc_v" => 2.72,
    "a_v" => 0.081,
    "series_ohm" => 0.08,
    "shunt_ohm" => 900,
    "alpha_il_a_k" => 0.00032,
    "beta_voc_v_k" => -0.006,
    "iam_b" => 0.035
  }
  @mppt %{
    "kind" => "mppt",
    "id" => "main",
    "min_v" => 0,
    "max_v" => 80,
    "tracking_efficiency" => 1,
    "conversion_efficiency" => 1
  }
  @det %{"kind" => "det_bus", "id" => "main", "bus_v" => 28, "conversion_efficiency" => 1}
  @string %{
    "channel" => "main",
    "count" => 1,
    "cells_per_group" => 8,
    "mask" => [1, 1],
    "harness_ohm" => 0.08,
    "blocking_v" => 0.35,
    "bypass_v" => 0.5,
    "temperature_k" => 301
  }
  @plate %{
    "id" => "mast",
    "frame" => "body",
    "shape" => "plate",
    "center_m" => [0.25, 0.5, 1],
    "axes" => [[1, 0, 0], [0, 1, 0]],
    "size_m" => [0.5, 1]
  }
  def config do
    s =
      Map.merge(@string, %{
        "groups_m" => [[0, 0, 0.5, 1], [0.5, 0, 1, 1]],
        "cell_grid" => [2, 4],
        "copy_pitch_m" => [0, 0]
      })

    panel = %{
      "id" => "wing",
      "normal_body" => [0, 0, 1],
      "origin_body_m" => [0, 0, 0],
      "in_plane_body" => [1, 0, 0],
      "outline_m" => [0, 0, 1, 1],
      "strings" => [s],
      "area_m2" => 1
    }

    %{
      "kind" => "solar_array",
      "shadow_model" => "cylindrical_point_sun",
      "panels" => [panel],
      "structure" => [@plate],
      "group_illumination" => "area_average",
      "solar_irradiance_w_m2" => 1361,
      "event_search" => %{
        "max_check_step_s" => 2,
        "time_tolerance_s" => 0.001,
        "max_iterations" => 32,
        "max_evaluations" => 10000
      },
      "electrical" => %{"cell" => @cell, "channels" => [@mppt]}
    }
  end

  defp sample(c, sun) do
    {:ok, s, _} = SolarArray.prepare(nil, nil, c)
    rows = Enum.map(s.panels, &%{"id" => &1.id, "incidence_cosine" => 1.0})
    {[row], e} = Shadow.apply_masks(s.shadow, sun, rows, s.electrical)
    {watts, _} = Electrical.evaluate(e, [row], 1361, %{})
    {row, watts}
  end

  test "union, front clipping, cell reduction and bypass topology" do
    c = config()
    {row, one} = sample(c, {0, 0, 1})
    assert row["active_lit_fraction"] == 0.5
    assert Enum.map(hd(row["string_copies"])["groups"], & &1["effective_mask"]) == [0.0, 1.0]

    box = %{
      @plate
      | "id" => "bus",
        "shape" => "box",
        "center_m" => [0.25, 0.5, 0],
        "size_m" => [0.5, 1, 1]
    }

    assert {row, one} == sample(%{c | "structure" => [box, @plate]}, {0, 0, 1})
    {half, two} = sample(c, {-0.25, 0, 1})
    assert half["active_lit_fraction"] == 0.5
    assert two > one
    {_, dark} = sample(%{c | "group_illumination" => "minimum_cell"}, {-0.25, 0, 1})
    assert dark == 0.0
    {_, det} = sample(put_in(c, ["electrical", "channels"], [@det]), {0, 0, 1})
    assert det == 0.0
  end

  test "panel events exclude inactive gaps and static masks still multiply each copy" do
    c = config()

    wire =
      Map.merge(@string, %{
        "groups_m" => [[0, 0, 0.4, 0.5], [0.6, 0, 1, 0.5]],
        "mask" => [0.75, 0.75],
        "count" => 2,
        "cell_grid" => [2, 4],
        "copy_pitch_m" => [0, 0.5]
      })

    c = put_in(c, ["panels", Access.at(0), "strings"], [wire])
    plate = %{@plate | "center_m" => [0.5, 0.25, 1], "size_m" => [0.2, 0.5]}
    {:ok, s, assumptions} = SolarArray.prepare(nil, nil, %{c | "structure" => [plate]})
    assert Enum.any?(assumptions["limits"], &String.contains?(&1, "absorbed thermal sunlight"))
    assert Shadow.flags(s.shadow, {0, 0, 1}, %{}) == [false]
    assert Shadow.flags(s.shadow, {0.2, 0, 1}, %{}) == [true]
    {[row], e} = Shadow.apply_masks(s.shadow, {0.2, 0, 1}, [%{"id" => "wing"}], s.electrical)
    [first, second] = row["string_copies"]
    assert_in_delta hd(first["groups"])["effective_mask"], 0.375, 1.0e-12
    assert hd(second["groups"])["effective_mask"] == 0.75
    assert length(hd(e.channels).strings) == 2
    {_, clear} = Shadow.apply_masks(s.shadow, {0, 0, 1}, [%{"id" => "wing"}], s.electrical)
    assert [%{count: 2, groups: [{16, 0.75}]}] = hd(clear.channels).strings
  end

  test "cylinder tolerance selects an enclosing prism and reports the achieved excess" do
    boom = %{
      "id" => "boom",
      "frame" => "body",
      "shape" => "cylinder",
      "base_m" => [0, 0, 0.1],
      "axis" => [0, 0, 1],
      "radius_m" => 0.5,
      "length_m" => 0.25
    }

    prepare = fn e ->
      SolarArray.prepare(nil, nil, %{
        config()
        | "structure" => [Map.put(boom, "max_radial_excess_m", e)]
      })
    end

    for invalid <- [nil, 0, -1, 0.051, "loose"] do
      assert_raise ArgumentError, fn -> prepare.(invalid) end
    end

    {:ok, fine, _} = prepare.(1.0e-9)
    assert [%{"sides" => 256}] = fine.shadow.cylinders
    {:ok, s, assumptions} = prepare.(0.001)
    assert [%{"sides" => 64, "radial_excess_m" => excess}] = s.shadow.cylinders
    assert excess <= 0.001

    assert Enum.any?(
             assumptions["limits"],
             &String.contains?(&1, "64 sides, radial excess #{excess}")
           )

    [ps] = Shadow.project(s.shadow, {0, 0, 1}, %{})
    {lit, _} = Shadow.Polygon.fractions({{0, 0, 1, 1}, 1, 1, 1}, ps)
    # Normal incidence, a quarter of the true disk lies on the panel.
    error = 1 - lit - :math.pi() / 16
    assert_in_delta error, (64 * :math.tan(:math.pi() / 64) - :math.pi()) / 16, 1.0e-12
  end

  test "invalid layouts fail before projection" do
    c = config()

    for bad <-
          [
            Map.delete(c, "event_search"),
            Map.put(c, "event_search", nil),
            Map.delete(c, "electrical") |> Map.put("bus_efficiency", 1),
            Map.put(c, "group_illumination", "guess"),
            put_in(c, ["structure", Access.at(0), "frame"], "unknown"),
            put_in(c, ["structure", Access.at(0), "axes"], [[0, 0, 1], [0, 0, 1]]),
            put_in(c, ["structure", Access.at(0), "size_m"], [0, 1]),
            %{c | "structure" => [@plate, @plate]},
            put_in(c, ["panels", Access.at(0), "area_m2"], 0.5),
            put_in(c, ["panels", Access.at(0), "in_plane_body"], [0, 0, 1])
          ] ++
            for(
              {k, v} <- [
                {"count", 65},
                {"count", 2},
                {"groups_m", [[0, 0, 0.6, 1], [0.5, 0, 1, 1]]},
                {"groups_m", [[0, 0, 0.5, 1], [0.5, 0, 2, 1]]},
                {"cell_grid", [2, 3]}
              ],
              do: put_in(c, ["panels", Access.at(0), "strings", Access.at(0), k], v)
            ) do
      assert_raise ArgumentError, fn -> SolarArray.prepare(nil, nil, bad) end
    end
  end

  defp reference_scene(kind) do
    c = config()

    box = %{
      @plate
      | "shape" => "box",
        "id" => "box",
        "size_m" => [0.4, 0.6, 0.5],
        "center_m" => [1.1, 0.5, if(kind == 0, do: 0.4, else: 0)]
    }

    plate = %{
      @plate
      | "size_m" => [1, 1],
        "center_m" => [0.5, 0.5, if(kind == 7, do: 0, else: 0.5)]
    }

    objects =
      case kind do
        i when i in [0, 1] ->
          [box]

        i when i in [2, 7] ->
          [plate]

        3 ->
          [
            %{
              "id" => "boom",
              "shape" => "cylinder",
              "base_m" => [0.42, 0.39, 0.1],
              "axis" => [0, 0, 1],
              "radius_m" => 0.115,
              "length_m" => 0.5,
              "frame" => "body"
            }
          ]

        4 ->
          [plate, %{box | "center_m" => [0.4, 0.35, 0.2], "size_m" => [0.4, 0.6, 0.3]}]

        k when k in [8, 9] ->
          [%{box | "center_m" => [0.55, 0.5, 0.5]}]

        k when k in [10, 11] ->
          [%{plate | "frame" => "wing"}]

        _ ->
          []
      end

    panels =
      if kind in [5, 6] or kind >= 8 do
        js =
          for {axis, pivot} <-
                Enum.take(
                  [{[0, 1, 0], [0.2, 0, 1]}, {[1, 0, 0], [0, 0.4, 1]}],
                  if(kind in [5, 8, 10], do: 1, else: 2)
                ) do
            %{
              "axis_body" => axis,
              "pivot_body_m" => pivot,
              "min_deg" => -60,
              "max_deg" => 60,
              "initial_deg" => 0,
              "park_deg" => 0,
              "max_rate_deg_s" => 3,
              "max_accel_deg_s2" => 1
            }
          end

        if kind >= 8 do
          [Map.put(hd(c["panels"]), "drive", %{"joints" => js})]
        else
          c["panels"] ++
            [
              Map.merge(hd(c["panels"]), %{
                "id" => "other",
                "origin_body_m" => [0, 0, 1],
                "drive" => %{"joints" => js}
              })
            ]
        end
      else
        c["panels"]
      end

    {:ok, s, _} = SolarArray.prepare(nil, nil, %{c | "panels" => panels, "structure" => objects})
    s.shadow
  end

  test "cell fractions match independent midpoint rays across structure and achieved hinges" do
    file = System.get_env("SOLAR_RAY_REFERENCE", "test/support/shadow_reference.json")
    %{"seed" => 8191, "grid" => 96, "rows" => rows} = File.read!(file) |> :json.decode()
    cases = Map.new(0..11, &{&1, reference_scene(&1)})

    errors =
      for [kind, sun, angles, expected] <- rows do
        [polys | _] =
          Shadow.project(cases[kind], List.to_tuple(sun), %{
            if(kind >= 8, do: "wing", else: "other") => angles
          })

        actual =
          for y <- [0, 0.5], x <- [0, 0.5] do
            {f, _} = Shadow.Polygon.fractions({{x, y, x + 0.5, y + 0.5}, 1, 1, 1}, polys)
            f
          end

        error = Enum.zip_with(actual, expected, &abs(&1 - &2)) |> Enum.max()
        assert error < 0.015, inspect({kind, sun, angles, expected, actual})
        {kind, error}
      end

    if System.get_env("SOLAR_RAY_REFERENCE"),
      do:
        IO.inspect(
          Enum.group_by(errors, &elem(&1, 0), &elem(&1, 1))
          |> Map.new(fn {k, x} -> {k, Enum.max(x)} end),
          label: "Maximum errors"
        )
  end

  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Pointing, Quaternion, StateVector}
  alias Orbital.Astro.{Environment.FixedEnvironment, SphericalScene}
  alias Orbital.MissionAnalysis.Resource.Battery

  test "a plate fixed to the receiver has invariant coverage for a fixed local ray" do
    for {kind, angles} <- [{10, [35]}, {11, [-28, 40]}] do
      [outer | rest] = angles
      local = {0.5, 0.25, 1}
      inner = Quaternion.increment({List.first(rest, 0), 0, 0})

      sun =
        Quaternion.rotate(Quaternion.increment({0, outer, 0}), Quaternion.rotate(inner, local))

      [polys] = Shadow.project(reference_scene(kind), sun, %{"wing" => angles})
      {lit, _} = Shadow.Polygon.fractions({{0, 0, 1, 1}, 1, 1, 1}, polys)
      assert_in_delta lit, 1 - 0.75 * 0.875, 1.0e-12
    end
  end

  defp frame, do: Frame.new!(:toy, :toy, :inertial)

  defp scene do
    env =
      FixedEnvironment.new!(frame(), Epoch.new!(0, :tai),
        starts_at_s: 0,
        ends_at_s: 4000,
        sun_direction: {0, 0, 1},
        rotation_rate_rad_s: 0,
        rotation_angle_rad: 0
      )

    SphericalScene.new!(
      CentralBody.new!(:toy, 1, equatorial_radius_km: 1),
      frame(),
      :tai,
      {FixedEnvironment, env}
    )
  end

  defp input(t, angle) do
    %{
      epoch_s: Epoch.to_seconds(Epoch.new!(t, :tai)),
      pointing: Pointing.new!(frame(), Quaternion.increment({0, angle, 0})),
      spacecraft_state: StateVector.new!({0, 0, 2}, {0, 0, 0}, Epoch.new!(t, :tai), frame()),
      phase: "hold",
      mode: %{"parameters" => %{"power_load_w" => 11}}
    }
  end

  defp turning(c) do
    j = %{
      "axis_body" => [0, 1, 0],
      "pivot_body_m" => [0.5, 0, 0],
      "min_deg" => -60,
      "max_deg" => 60,
      "initial_deg" => -40,
      "park_deg" => 55,
      "max_rate_deg_s" => 5,
      "max_accel_deg_s2" => 5
    }

    c
    |> put_in(["panels", Access.at(0), "drive"], %{
      "joints" => [j],
      "command" => %{"kind" => "park"}
    })
    |> put_in(["structure", Access.at(0), "frame"], "wing")
  end

  test "contact brackets follow attitude and achieved hinge motion" do
    for moving <- [false, true] do
      c = if moving, do: turning(config()), else: config()
      {:ok, s, _} = SolarArray.prepare(nil, scene(), c)
      offset = if moving, do: 0.5, else: 0
      sample = fn _, t, cache -> {input(t, if(moving, do: 0, else: -40 + 5 * t)), cache} end
      {events, plans, _} = Shadow.Search.run(s, [{%{mode: %{}}, 0, 20}], sample, nil)
      assert Enum.map(events, & &1["kind"]) == ["entry", "exit"]
      assert length(plans) == if(moving, do: 1, else: 0)

      for {event, angle} <- Enum.zip(events, [-:math.atan(0.5) * 180 / :math.pi(), 45]) do
        expected = offset + (angle + 40) / 5
        assert_in_delta event["epoch_s"], expected, 0.001
        assert event["upper_s"] - event["lower_s"] <= 0.001

        for delta <- [-1.0e-8, 1.0e-8] do
          theta = (angle + delta) * :math.pi() / 180

          {sun, angles} =
            if moving,
              do: {{0, 0, 1}, %{"wing" => [angle + delta]}},
              else: {{-:math.sin(theta), 0, :math.cos(theta)}, %{}}

          [polys] = Shadow.project(s.shadow, sun, angles)

          assert_in_delta elem(Shadow.Polygon.fractions({{0, 0, 1, 1}, 1, 1, 1}, polys), 0),
                          1,
                          1.0e-9
        end
      end
    end
  end

  test "the same obscured area changes reserve by wiring and illumination rule" do
    for {x, rule} <- [{0.25, "area_average"}, {0.5, "area_average"}, {0.5, "minimum_cell"}] do
      g = %{
        config()
        | "structure" => [%{@plate | "center_m" => [x, 0.5, 1]}],
          "group_illumination" => rule
      }

      cfg = %{
        "generation" => g,
        "initial_wh" => 20,
        "capacity_wh" => 30,
        "reserve_wh" => 18.5,
        "charge_efficiency" => 1,
        "discharge_efficiency" => 1,
        "phase_load_w" => %{"hold" => 0}
      }

      {:ok, s, _} = Battery.prepare(nil, scene(), cfg)
      {:ok, next, result} = Battery.step(Battery.initial(s), input(1800, 0), 3600, s)
      assert next["shadowed_s"] == %{"wing" => 3600.0}
      expected = if x == 0.5 and rule == "area_average", do: :supported, else: :violated
      assert Orbital.MissionAnalysis.Path.Result.outcome(result) == expected
      assert result.metrics["generation_w"] <= s.generation_session.electrical.bound_peak

      energy =
        cond do
          x == 0.25 -> 18.347976929296
          rule == "area_average" -> 18.562741549158
          true -> 9.0
        end

      assert_in_delta next["energy_wh"], energy, 1.0e-10
      assert Battery.transfer(s, 0) == :unknown
      assert Battery.reserve_bound(s, [], [], 0) == :unknown
      assert SolarArray.fixed_pose_bound(s.generation_session, nil, nil, nil, nil) == :unknown
    end
  end

  defp replay(g, source \\ fn _, t -> {:ok, input(t, 0).spacecraft_state} end) do
    cfg = %{
      "generation" => g,
      "initial_wh" => 20,
      "capacity_wh" => 30,
      "reserve_wh" => 18.5,
      "charge_efficiency" => 1,
      "discharge_efficiency" => 1,
      "phase_load_w" => %{"hold" => 0}
    }

    {:ok, s, _} = Battery.prepare(nil, scene(), cfg)

    model = %{
      id: "pack",
      session: s,
      initial: Battery.initial(s),
      module: Battery,
      boundary_status: :complete,
      assumptions: %{}
    }

    {:ok, other, _} =
      Battery.prepare(nil, scene(), %{
        cfg
        | "generation" => %{"kind" => "constant", "power_w" => 11}
      })

    plain = %{model | id: "other", session: other, initial: Battery.initial(other)}

    policy = %{
      resources: %{
        sample_steps_s: [20.0],
        max_intervals_per_asset: 100,
        max_evaluations: 500,
        compact_replay: false
      },
      horizon: %{start: Epoch.new!(0, :tai), stop: Epoch.new!(20, :tai)}
    }

    mode = %{"name" => "hold", "parameters" => %{"power_load_w" => 11}}

    seg = %{
      mode: mode,
      start: 0,
      stop: 20,
      scope: "terminal",
      phase: "hold",
      profile: Orbital.Attitude.Profile.hold(0, 20, {1, 0, 0, 0})
    }

    cache = %{resource: %{policy: policy.resources, evaluations: 0}}

    {:ok, r, _} =
      Orbital.MissionAnalysis.Resource.Runner.sampled(
        %{id: "asset"},
        [seg],
        [],
        [model, plain],
        policy,
        source,
        cache,
        false
      )

    Orbital.MissionAnalysis.ReportData.encode(r)
  end

  test "driven search reuses a shared endpoint only within a segment" do
    {:ok, s, _} = SolarArray.prepare(nil, scene(), turning(config()))
    sample = fn _, t, times -> {input(t, 0), [t | times]} end
    seg = %{mode: %{}}
    next = Map.put(seg, :phase, "next")
    {[], _, times} = Shadow.Search.run(s, [{seg, 0, 1}, {seg, 1, 2}, {next, 2, 3}], sample, [])
    assert Enum.count(times, &(&1 == 1)) == 1
    assert Enum.count(times, &(&1 == 2)) == 2
  end

  test "Earth occultation suspends structural contacts and duration in umbra" do
    source = fn _, t ->
      {:ok, StateVector.new!({(t - 10) / 5, 0, -2}, {0.2, 0, 0}, Epoch.new!(t, :tai), frame())}
    end

    result = replay(config(), source)
    level = hd(hd(result["models"])["levels"])
    [exit_event, entry] = level["structural_contacts"]
    assert exit_event["kind"] == "exit"
    assert entry["kind"] == "entry"
    assert_in_delta exit_event["epoch_s"], 5, 0.001
    assert_in_delta entry["epoch_s"], 15, 0.001
    assert_in_delta level["final_state"]["shadowed_s"]["wing"], 10, 0.001

    # The pointing sweeps across the plate and back while fully occulted.
    {:ok, s, _} = SolarArray.prepare(nil, scene(), config())

    sample = fn _, t, cache ->
      {:ok, state} = source.(nil, t)
      {%{input(t, 60 - 15 * abs(t - 10)) | spacecraft_state: state}, cache}
    end

    assert {[], [], _} = Shadow.Search.run(s, [{%{}, 6, 14}], sample, nil)
  end

  test "shared mesh keeps the original command and fails closed on search exhaustion" do
    g = turning(config())
    r = replay(g)
    assert r["status"] == "supported"
    [a, b] = Enum.map(r["models"], &hd(&1["levels"]))
    assert a["requested_interval_count"] == 3
    assert Enum.map(a["samples"], & &1["ends_at_s"]) == Enum.map(b["samples"], & &1["ends_at_s"])
    assert get_in(a, ["final_state", "arrays", "wing", "angles_deg"]) == [55.0]

    assert_in_delta a["final_state"]["shadowed_s"]["wing"],
                    (45 + :math.atan(0.5) * 180 / :math.pi()) / 5,
                    0.001

    assert replay(put_in(g, ["event_search", "max_evaluations"], 2))["status"] == "unknown"
  end

  test "contact refinement integrates the crossing against a fine midpoint reference" do
    {:ok, s, _} = SolarArray.prepare(nil, scene(), config())
    sample = fn _, t, ctx -> {input(t, -40 + 5 * t), ctx} end
    {events, _, _} = Shadow.Search.run(s, [{%{}, 0, 20}], sample, nil)
    edges = Enum.map(events, & &1["epoch_s"])

    integrate = fn n, extra ->
      grid = Enum.sort(for(i <- 0..n, do: 20 * i / n) ++ extra)

      grid
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.sum_by(fn [a, b] ->
        t = (a + b) / 2
        {:ok, w, _} = SolarArray.evaluate(input(t, -40 + 5 * t), s)
        w * (b - a) / 3600
      end)
    end

    ref = integrate.(4000, edges)
    drift = abs(ref - integrate.(2000, edges))
    if System.get_env("SOLAR_RAY_REFERENCE"), do: IO.inspect(drift, label: "reference drift")
    assert drift < 1.0e-8

    for n <- [5, 10, 20, 40, 80, 160] do
      errors = for cuts <- [[], edges], do: abs(integrate.(n, cuts) - ref)
      if System.get_env("SOLAR_RAY_REFERENCE"), do: IO.inspect({20 / n, ref, errors})
      if n == 160, do: assert(Enum.max(errors) < 2.0e-6)
    end
  end

  if System.get_env("SOLAR_SHADOW_TIMING") do
    @tag timeout: 180_000
    test "scan the largest adjacent power change" do
      {:ok, s, _} = SolarArray.prepare(nil, scene(), config())

      watts = fn t ->
        {:ok, w, _} = SolarArray.evaluate(input(t, -40 + 5 * t), s)
        w
      end

      scan = fn start, dt, n ->
        {_, max_change} =
          Enum.reduce(1..n, {watts.(start), {0.0, start}}, fn k, {prev, best} ->
            t = start + k * dt
            w = watts.(t)
            {w, max(best, {abs(w - prev), t})}
          end)

        IO.inspect(max_change, label: "maximum delta W, time s")
      end

      {_, t} = scan.(0, 1.0e-4, 200_000)
      scan.(t - 2.0e-4, 1.0e-7, 3000)
    end

    test "bounded scalar timing" do
      for count <- [1, 4, :box, :cylinder], nu <- [1, 4, 16] do
        objects =
          case count do
            :cylinder ->
              [
                %{
                  "id" => "boom",
                  "shape" => "cylinder",
                  "frame" => "body",
                  "axis" => [0, 0, 1],
                  "base_m" => [0.75, 0.5, 0.1],
                  "length_m" => 0.25,
                  "radius_m" => 0.5
                }
              ]

            :box ->
              [
                %{
                  @plate
                  | "shape" => "box",
                    "center_m" => [0.75, 0.5, 0.225],
                    "size_m" => [1, 1, 0.25]
                }
              ]

            _ ->
              for i <- 1..count,
                  do: %{@plate | "id" => "plate-#{i}", "center_m" => [0.2 * i, 0.5, 1]}
          end

        {:ok, s, _} = SolarArray.prepare(nil, scene(), %{config() | "structure" => objects})

        repeats = if count == :cylinder, do: 100, else: 1000

        {us, _} =
          :timer.tc(fn ->
            for k <- 1..repeats do
              [ps] = Shadow.project(s.shadow, {0.1 + k / (10 * repeats), 0.3, 1}, %{})
              Shadow.Polygon.fractions({{0, 0, 1, 1}, nu, nu, 1}, ps)
            end
          end)

        IO.inspect({count, nu * nu, us * 1000 / repeats}, label: "objects, cells, ns/panel")
      end

      {:ok, s, _} = SolarArray.prepare(nil, scene(), turning(config()))
      i = Map.merge(input(1, 0), %{arrays: SolarArray.Drive.initial(s.drives), duration_s: 2})
      {us, _} = :timer.tc(fn -> for _ <- 1..1000, do: SolarArray.evaluate(i, s) end)
      IO.inspect(us, label: "articulated ns/sample")
    end
  end
end
