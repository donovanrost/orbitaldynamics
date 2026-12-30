defmodule Orbital.CoverageTest do
  use ExUnit.Case, async: true
  alias Orbital.Coverage
  alias Orbital.Coverage.Truth
  alias Orbital.Astro.EarthOrientation.{Timeline, Matrix}
  alias Orbital.Foundation.{CentralBody, Epoch, Vector3}
  @earth CentralBody.earth()
  @r 7000.0
  @rate :math.sqrt(
          @earth.mu_km3_s2 / :math.pow(@r, 3) *
            (1 + 1.5 * @earth.j2 * :math.pow(@earth.equatorial_radius_km / @r, 2))
        )
  @era 7.29211514670698e-5
  @equator [%{"position_km" => [@r, 0, 0], "velocity_km_s" => [0, @r * @rate, 0]}]
  @base [
    epoch_s: 0,
    duration_s: 15000,
    sensor: %{"half_angle_deg" => 40},
    grid: %{"points" => [[0, 0]]},
    intervals: true
  ]

  setup_all do
    {_, 0} = System.cmd(Path.expand("native/coverage/build"), [], stderr_to_stdout: true)
    :ok
  end

  test "overflow inside a preflighted orbit returns a bad argument" do
    Coverage.Native.load!()
    pack = fn values -> for x <- values, into: <<>>, do: <<x::float>> end
    arc = pack.([7000, 0, 0, 1.7e308, 0, 0, 7000, 0, 0, 0, 0, 0])
    frames = :binary.copy(pack.([1, 0, 0, 0, 1, 0, 0, 0, 1, 1, 0, 0]), 2)
    site = pack.([0, 6378, 0, 0, 1, 0, 0, 1, 0])
    sensor = pack.([40, 90, 90, 0, 50_000, -90, 90])

    assert_raise ArgumentError, fn ->
      Coverage.Native.scan([{arc, pack.([0, 1, 0])}], frames, site, sensor, {
        5.0,
        5.0,
        0.01,
        1.0,
        1,
        true,
        true
      })
    end
  end

  test "circular equatorial duration and interior gaps across chunks" do
    result = Coverage.run!(@equator, @base)
    angle = 40 * :math.pi() / 180
    lambda = :math.asin(@r / 6378.137 * :math.sin(angle)) - angle
    duration = 2 * lambda / (@rate - @era)
    gap = 2 * :math.pi() / (@rate - @era) - duration
    [spans] = result["intervals"]
    assert length(spans) >= 2
    for [a, b] <- spans, do: assert_in_delta(b - a, duration, 0.003)
    assert_in_delta hd(result["cells"]["revisit_mean_s"]), gap, 0.003
  end

  test "polar repeat is the measured nodal period" do
    d = Truth.design(1, 90)
    %{orbits: {{_, data}}} = Orbital.Astro.Constellation.expand!(d, {1, 0, 0}, 365.2422 * 86400)
    r = Coverage.run!(d, Keyword.merge(@base, grid: %{"points" => [[90, 0]]}, duration_s: 14000))
    [[[a, b], [c, _]]] = r["intervals"]
    assert_in_delta c - b, data["period_s"] - (b - a), 0.005
  end

  test "explicit weights, never and always visible, non-grid end and censoring" do
    opts =
      Keyword.merge(@base,
        duration_s: 13.25,
        output_step_s: 5,
        grid: %{"points" => [[90, 0, 3], [0, 79.54, 1]]}
      )

    r = Coverage.run!(@equator, opts)
    assert r["intervals"] == [[[0.0, 13.25]], []]
    assert r["cells"]["revisit_max_s"] == [:null, :null]
    assert r["cells"]["never_covered"] == [false, true]
    assert r["cells"]["time_average_gap_s"] == [0, 13.25]
    assert r["cells"]["response_mean_s"] == [0, 6.625]
    assert r["cells"]["response_max_s"] == [0, 13.25]
    assert r["aggregates"]["access_mean_s"]["null_weight"] == 3
    assert r["aggregates"]["coverage_fraction"]["mean"] == 0.25
    assert r["aggregates"]["coverage_fraction"]["p50"] == 0
    assert r["coverage_vs_time"]["elapsed_s"] == [0, 5, 10, 13.25]
    assert r["coverage_vs_time"]["instantaneous"] == List.duplicate(0.25, 4)
    assert r["coverage_vs_time"]["cumulative"] == List.duplicate(0.25, 4)
  end

  test "a solar limit clips an otherwise continuous rectangular access" do
    t = 4.321
    {:ok, timeline} = Timeline.prepare(:nominal, Epoch.new!(0, :utc), Epoch.new!(10, :utc))

    {:ok, sun, _} =
      Orbital.Astro.Environment.AnalyticSun.geometry(Epoch.new!(t, :utc), :earth, :eci_j2000)

    up = Orbital.Foundation.Ellipsoid.normal(0, 79.54)

    elevation =
      :math.asin(Vector3.dot(up, Matrix.rotate(Truth.matrix(timeline, t), sun))) * 180 /
        :math.pi()

    sensor = %{"along_deg" => 30, "across_deg" => 20, "min_sun_deg" => elevation}
    opts = Keyword.merge(@base, duration_s: 10, grid: %{"points" => [[0, 79.54]]}, sensor: sensor)
    assert [[[+0.0, stop]]] = Coverage.run!(@equator, opts)["intervals"]
    assert_in_delta stop, t, 0.002
  end

  test "a sub-step pass is missed and recovered" do
    opts =
      Keyword.merge(@base,
        duration_s: 10,
        grid: %{"points" => [[0, 79.83]]},
        sensor: %{"half_angle_deg" => 0.8}
      )

    assert Coverage.run!(@equator, opts)["intervals"] == [[]]
    assert [[[a, b]]] = Coverage.run!(@equator, Keyword.put(opts, :step_s, 1))["intervals"]
    assert b - a < 4
  end

  test "index agrees with unscreened predicates and worker count does not affect identity" do
    for sensor <- [
          %{"half_angle_deg" => 90},
          %{"half_angle_deg" => 35},
          %{
            "along_deg" => 35,
            "across_deg" => 60,
            "max_off_nadir_deg" => 55,
            "min_sun_deg" => -10,
            "max_sun_deg" => 60,
            "min_elevation_deg" => 15,
            "max_range_km" => 2500
          }
        ] do
      opts =
        Keyword.merge(@base, duration_s: 3741.3, grid: %{"resolution_deg" => 7}, sensor: sensor)

      d = Truth.design(3, 88)
      r = Coverage.run!(d, opts)
      assert r == Coverage.run!(d, Keyword.put(opts, :workers, 1))
      assert r == elem(Coverage.profile!(d, opts, :brute), 0)
      assert r["aggregates"]["accesses"]["max"] > 0
    end
  end

  test "nominal substep rotation against the full timeline" do
    t = 820_497_600
    {:ok, timeline} = Timeline.prepare(:nominal, Epoch.new!(t, :utc), Epoch.new!(t + 86400, :utc))

    errors =
      for k <- 0..23, dt <- [1, 4.5, 9.99], p <- [{6378, 0, 0}, {0, 6378, 0}, {0, 0, 6378}] do
        a = t + k * 3600
        approx = Matrix.multiply(Matrix.rz(dt * @era), Truth.matrix(timeline, a))
        full = Truth.matrix(timeline, a + dt)
        Vector3.norm(Vector3.subtract(Matrix.rotate(full, p), Matrix.rotate(approx, p))) * 1000
      end

    assert Enum.max(errors) < 1
  end

  test "multiple shells, prefix selection, closed time series and compact output" do
    d = Truth.design(3)

    sso = %{
      "id" => "b",
      "type" => "planes",
      "inclination_deg" => "sso",
      "altitude_km" => 700,
      "planes" => [%{"ltan_h" => 6, "count" => 3, "phase_deg" => 90}]
    }

    design = %{"shells" => d["shells"] ++ [sso]}

    opts =
      Keyword.merge(@base,
        grid: %{"resolution_deg" => 9},
        size: 4,
        output_step_s: 113,
        duration_s: 3650.5
      )

    r = Coverage.run!(design, opts)
    assert r["inputs"]["size"] == 4
    assert r["sha256"] == Orbital.Artifact.Encoding.content_digest(Map.delete(r, "sha256"))
    curve = r["coverage_vs_time"]
    n = length(r["intervals"])

    for {t, i} <- Enum.with_index(curve["elapsed_s"]) do
      on =
        Enum.count(r["intervals"], fn row ->
          Enum.any?(row, fn [a, b] -> a <= t and t <= b end)
        end)

      ever = Enum.count(r["intervals"], fn row -> row != [] and hd(hd(row)) <= t end)
      assert Enum.at(curve["instantaneous"], i) == on / n
      assert Enum.at(curve["cumulative"], i) == ever / n
    end

    compact = Coverage.run!(design, Keyword.merge(opts, cells: false, intervals: false))
    refute Map.has_key?(compact, "cells")
    refute Map.has_key?(compact, "intervals")
    assert compact["aggregates"] == r["aggregates"]
  end

  test "reject invalid orbits, fields and resolution controls" do
    for options <- [
          [step_s: 0],
          [sensor: %{"half_angle_deg" => 50, "typo" => 5}],
          [sensor: %{"along_deg" => 90, "across_deg" => 5}],
          [sensor: %{"half_angle_deg" => 5, "max_sun_deg" => 2, "min_sun_deg" => 4}]
        ] do
      assert_raise ArgumentError, fn -> Coverage.run!(@equator, Keyword.merge(@base, options)) end
    end

    assert_raise ArgumentError, fn ->
      Coverage.run!([%{"position_km" => [7000, 0, 0], "velocity_km_s" => [0, 20, 0]}], @base)
    end
  end

  @tag :integration
  @tag timeout: 300_000
  test "independent per-member dense access and gap statistics" do
    points = for i <- 0..49, do: [-60 + i * 2.4, rem(i * 137, 360) - 180]

    custom = %{
      "shells" => [
        %{
          "id" => "a",
          "type" => "planes",
          "altitude_km" => 600,
          "inclination_deg" => 53,
          "missing" => [[0, 1]],
          "planes" => [
            %{"raan_deg" => 20, "phases_deg" => [320, 15, 90]},
            %{"ltan_h" => 6, "inclination_deg" => "sso", "count" => 3, "phase_deg" => 10}
          ]
        }
      ]
    }

    for {n, d, sensor} <- [
          {custom, 7200, %{"half_angle_deg" => 45}},
          {1, 86400, %{"half_angle_deg" => 45}},
          {24, 21600, %{"half_angle_deg" => 35}},
          {3, 10800,
           %{"along_deg" => 35, "across_deg" => 30, "min_sun_deg" => 5, "max_off_nadir_deg" => 40}}
        ] do
      opts =
        Keyword.merge(@base,
          duration_s: d,
          step_s: 1,
          grid: %{"points" => points},
          sensor: sensor
        )

      r = Coverage.run!(if(is_map(n), do: n, else: Truth.design(n)), opts)
      truth = Truth.intervals(n, points, sensor, d)

      assert Enum.any?(truth, &(&1 != []))

      for {spans, i} <- Enum.with_index(truth) do
        actual = Enum.at(r["intervals"], i)
        assert length(spans) == length(actual)

        for {a, b} <- Enum.zip(List.flatten(spans), List.flatten(actual)),
            do: assert_in_delta(a, b, 0.002)

        check_metrics(r["cells"], i, spans, d)
      end
    end
  end

  defp check_metrics(c, i, spans, t) do
    durations = for [a, b] <- spans, do: b - a
    interior = for [[_, b], [a, _]] <- Enum.chunk_every(spans, 2, 1, :discard), do: a - b
    first = if spans == [], do: t, else: hd(hd(spans))
    last = if spans == [], do: t, else: t - List.last(List.last(spans))
    gaps = if spans == [], do: [t], else: [first, last | interior]
    tag = Enum.sum(for g <- gaps, do: g * g) / t
    value = fn key -> Enum.at(c[key], i) end
    assert value.("accesses") == length(spans)

    assert_in_delta value.("coverage_fraction"),
                    Enum.sum(durations) / t,
                    (1 + length(spans)) * 0.004 / t

    for {key, x} <- [
          {"max_gap_s", Enum.max(gaps)},
          {"response_max_s", Enum.max(gaps)},
          {"leading_gap_s", first},
          {"trailing_gap_s", last}
        ],
        do: assert_in_delta(value.(key), x, 0.004)

    assert_in_delta value.("time_average_gap_s"), tag, 0.008
    assert_in_delta value.("response_mean_s"), tag / 2, 0.004

    for {prefix, list} <- [{"revisit", interior}, {"access", durations}] do
      if list == [] do
        assert value.(prefix <> "_mean_s") == :null
        assert value.(prefix <> "_max_s") == :null
      else
        assert_in_delta value.(prefix <> "_mean_s"), Enum.sum(list) / length(list), 0.004
        assert_in_delta value.(prefix <> "_max_s"), Enum.max(list), 0.004
      end
    end
  end
end
