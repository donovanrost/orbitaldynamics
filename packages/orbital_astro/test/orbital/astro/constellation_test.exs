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

  defp expand(shell, n), do: Constellation.expand!(%{"shells" => [shell]}, n, [1, 0, 0], @year)

  test "Walker delta and star spans, slot spacing, and adjacent-plane phasing" do
    for {type, i, t, p, f, span} <- [
          {"walker_delta", 56, 24, 3, 1, 360},
          {"walker_delta", 52, 48, 8, 1, 360},
          {"walker_star", 86.4, 66, 6, 2, 180}
        ] do
      {members, %{"example" => cal}} = expand(walker(type, i, t, p, f), t)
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
      "type" => "sso",
      "altitude_km" => 600,
      "planes" => [%{"count" => 8, "ltan_h" => 12, "phase_deg" => 0}]
    }

    for shell <- [sso, walker("walker_delta", 33, 8, 1, 0)] do
      {members, %{"example" => cal}} = expand(shell, 8)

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
end
