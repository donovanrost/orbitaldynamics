defmodule Orbital.Astro.ConstellationTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Constellation, OrbitDesign, Propagators.J2}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, Vector3}

  @year 31_556_925.216
  defp walker(type, inc, t, p, f) do
    %{
      "type" => type,
      "id" => "example",
      "altitude_km" => 590,
      "inclination_deg" => inc,
      "total" => t,
      "planes" => p,
      "phasing" => f,
      "raan_deg" => 0,
      "phase_deg" => 0
    }
  end

  defp expand(shell, n) do
    e = Constellation.expand!(%{"shells" => [shell]}, [1, 0, 0], @year)
    slots = Constellation.prefix!(e, n)
    {states, _} = Constellation.states(e, slots)

    {Enum.zip_with(slots, states, &Map.put(&1, "initial_state", &2)),
     hd(e.evidence["classes"])["calibration"]}
  end

  test "Walker delta and star spans, slot spacing, and adjacent-plane phasing" do
    for {type, i, t, p, f, span} <- [
          {"walker_delta", 56, 24, 3, 1, 360},
          {"walker_delta", 52, 48, 8, 1, 360},
          {"walker_star", 86.4, 66, 6, 2, 180}
        ] do
      {members, cal} = expand(walker(type, i, t, p, f), t)
      assert_in_delta cal["mean_inclination_deg"], i, 1.0e-6
      assert length(Enum.uniq_by(members, &{&1["plane"], &1["slot"]})) == t

      for m <- members do
        assert_in_delta m["raan_deg"], m["plane"] * span / p, 1.0e-10
        phase = (m["slot"] * p + m["plane"] * f) * 360 / t
        assert_in_delta m["nodal_phase_deg"], phase - 360 * floor(phase / 360), 1.0e-10

        if type == "walker_delta" do
          assert Enum.any?(members, fn other ->
                   abs(
                     :math.sin((other["raan_deg"] - m["raan_deg"] - span / p) * :math.pi() / 360)
                   ) < 1.0e-10 and
                     abs(
                       :math.sin(
                         (other["nodal_phase_deg"] - m["nodal_phase_deg"] - 360 * f / t) *
                           :math.pi() / 360
                       )
                     ) < 1.0e-10
                 end)
        end
      end
    end
  end

  test "circular SSO inclination reproduces Vallado example 11-2 at print precision" do
    body = %{
      CentralBody.earth()
      | equatorial_radius_km: 6378.1363,
        j2: 0.00108263,
        mu_km3_s2: 398_600.4415
    }

    # Use the example's sidereal-second day conversion for this reproduction.
    year_s = 365.2421897 * 86164.0989036973

    assert Float.round(OrbitDesign.sun_synchronous_inclination_deg!(body, 800, year_s), 5) ==
             98.62682
  end

  test "node period, scale and angle convention preserve independently propagated states" do
    body = CentralBody.earth()
    assert_in_delta OrbitDesign.sun_synchronous_inclination_deg!(body, 705, @year), 98.2, 0.05

    sso = %{
      "id" => "example",
      "type" => "planes",
      "inclination_deg" => "sso",
      "altitude_km" => 600,
      "planes" => [%{"count" => 8, "ltan_h" => 12, "phase_deg" => 0}]
    }

    for shell <- [sso, walker("walker_delta", 33, 8, 1, 0)] do
      {members, cal} = expand(shell, 8)

      assert_in_delta cal["mean_radius_km"] - body.equatorial_radius_km,
                      shell["altitude_km"],
                      0.001

      if shell == sso, do: assert_in_delta(cal["node_rate_deg_s"] * @year, 360, 0.00036)
      [a, b | _] = Enum.sort_by(members, & &1["slot"])
      assert b["nodal_phase_deg"] == 45

      state = fn m ->
        cart = m["initial_state"]

        StateVector.new!(
          List.to_tuple(cart["position_km"]),
          List.to_tuple(cart["velocity_km_s"]),
          Epoch.new!(0, :utc),
          Frame.earth_inertial_j2000()
        )
      end

      period = cal["period_s"]
      tau = period / 8
      angle = -cal["node_rate_deg_s"] * tau * :math.pi() / 180

      for dt <- [0, 86400] do
        {:ok, reference} = J2.coast(state.(a), body, dt + tau, 10)
        {:ok, actual} = J2.coast(state.(b), body, dt, 10)
        {x, y, z} = reference.position_km

        rotated =
          {x * :math.cos(angle) - y * :math.sin(angle),
           x * :math.sin(angle) + y * :math.cos(angle), z}

        assert Vector3.norm(Vector3.subtract(actual.position_km, rotated)) < 0.001
      end

      separation = fn dt ->
        phases =
          for m <- [a, b] do
            {:ok, s} = J2.coast(state.(m), body, dt, 10)
            {x, y, _} = h = Vector3.cross(s.position_km, s.velocity_km_s)
            node = {-y, x, 0}

            :math.atan2(
              Vector3.dot(Vector3.cross(node, s.position_km), h) / Vector3.norm(h),
              Vector3.dot(node, s.position_km)
            ) * 180 / :math.pi()
          end

        List.last(phases) - hd(phases)
      end

      delta = separation.(floor(86400 / period) * period) - separation.(0)
      assert abs(delta - 360 * round(delta / 360)) < 0.005
    end
  end

  test "reject ambiguous Walker layouts and equatorial nodes" do
    for {i, t, p, f} <- [{0, 16, 4, 1}, {180, 16, 4, 1}, {53, 15, 4, 1}, {53, 16, 4, 4}] do
      assert_raise ArgumentError, fn -> expand(walker("walker_delta", i, t, p, f), 1) end
    end
  end

  defp resolve(shells, year \\ @year),
    do: Constellation.expand!(%{"shells" => shells}, [1, 0, 0], year)

  test "Walker planes round trip including large offsets and nominal gaps" do
    for {type, span} <- [{"walker_delta", 360}, {"walker_star", 180}] do
      shell =
        Map.merge(walker(type, 53, 35, 5, 4), %{
          "phase_deg" => 345,
          "raan_deg" => 327,
          "missing" => [[2, 4]]
        })

      e = resolve([shell])
      explicit = e.evidence["resolved_design"]["shells"]
      assert resolve(explicit) === e

      for {p, j} <- Enum.with_index(hd(explicit)["planes"]),
          {phase, s} <- Enum.with_index(p["phases_deg"]) do
        assert_in_delta p["raan_deg"], rem(327 + j * div(span, 5), 360), 1.0e-10
        assert_in_delta phase, :math.fmod(345 + (4 * j + 5 * s) * 360 / 35, 360), 1.0e-10
      end
    end
  end

  @plane %{"raan_deg" => 0, "phases_deg" => [300, 10, 95]}
  @custom %{
    "type" => "planes",
    "id" => "b",
    "altitude_km" => 590,
    "inclination_deg" => 53,
    "planes" => [
      @plane,
      %{"ltan_h" => 6, "inclination_deg" => "sso", "count" => 4, "phase_deg" => 1}
    ]
  }
  test "local noon just west of zero resolves to a replayable node" do
    sun = {1, -1.0e-17, 0}
    plane = %{"ltan_h" => 12, "count" => 1, "phase_deg" => 0}
    design = %{"shells" => [%{@custom | "planes" => [plane]}]}
    e = Constellation.expand!(design, sun, @year)
    assert [%{"raan_deg" => 0.0}] = e.slots
    assert Constellation.expand!(e.evidence["resolved_design"], sun, @year) === e
  end

  test "gaps filter the global order without changing slot labels or class allocation" do
    a = walker("walker_delta", 53, 12, 3, 1)
    intact = resolve([a, @custom])
    gaps = resolve([Map.put(a, "missing", [[0, 0]]), Map.put(@custom, "missing", [[1, 2]])])
    assert tuple_size(gaps.orbits) == 2

    assert gaps.slots ==
             Enum.reject(intact.slots, fn s ->
               {s["shell"], s["plane"], s["slot"]} in [{"example", 0, 0}, {"b", 1, 2}]
             end)

    assert Constellation.prefix!(gaps, 5) == Enum.take(gaps.slots, 5)
    assert_raise ArgumentError, fn -> Constellation.prefix!(gaps, 18) end
  end

  test "reject invalid targets, layout fields and gaps" do
    for shell <- [
          Map.put(@custom, "extra", 1),
          %{@custom | "type" => "bad"},
          Map.delete(@custom, "altitude_km"),
          Map.delete(@custom, "inclination_deg"),
          %{@custom | "altitude_km" => 149},
          %{@custom | "altitude_km" => 2001},
          %{@custom | "inclination_deg" => 180},
          %{@custom | "inclination_deg" => -1},
          %{@custom | "planes" => []},
          %{
            @custom
            | "inclination_deg" => 0,
              "planes" => [Map.put(@plane, "inclination_deg", 50)]
          }
        ] do
      assert_raise ArgumentError, fn -> resolve([shell]) end
    end

    for plane <-
          [
            Map.delete(@plane, "raan_deg"),
            Map.put(@plane, "ltan_h", 2),
            Map.put(@plane, "extra", 1),
            Map.put(@plane, "count", 3),
            %{@plane | "raan_deg" => 360},
            %{"ltan_h" => 24, "count" => 1, "phase_deg" => 0},
            %{"raan_deg" => 2, "count" => 6001, "phase_deg" => 0},
            %{"raan_deg" => 2, "count" => 0, "phase_deg" => 0}
          ] ++
            Enum.map(
              [[], [10, 10], [300, 95, 10], [360], List.duplicate(1, 6001)],
              &%{@plane | "phases_deg" => &1}
            ) do
      assert_raise ArgumentError, fn -> resolve([%{@custom | "planes" => [plane]}]) end
    end

    for missing <- [
          nil,
          [1],
          [[0, 1], [0, 1]],
          [[2, 0]],
          [[0, 3]],
          [[-1, 0]],
          [[0, 0], [0, 1], [0, 2]]
        ] do
      assert_raise ArgumentError, fn ->
        resolve([Map.put(%{@custom | "planes" => [@plane]}, "missing", missing)])
      end
    end

    assert_raise ArgumentError, ~r/duplicate shell/, fn -> resolve([@custom, @custom]) end
    assert_raise ArgumentError, ~r/no circular/, fn -> resolve([@custom], 1) end
  end

  test "coincidence across shells checks both circular coordinates on active slots" do
    a = walker("walker_delta", 53, 1, 1, 0)

    b = %{
      @custom
      | "planes" => [%{"raan_deg" => 359.9999999995, "phases_deg" => [359.9999999995, 10]}]
    }

    assert_raise ArgumentError, ~r/coincident/, fn -> resolve([a, b]) end
    assert length(resolve([a, Map.put(b, "missing", [[0, 0]])]).slots) == 2
    assert length(resolve([a, %{b | "inclination_deg" => 54}]).slots) == 3
  end
end
