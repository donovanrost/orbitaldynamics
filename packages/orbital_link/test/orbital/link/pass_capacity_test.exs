defmodule Orbital.Link.PassCapacityTest do
  use ExUnit.Case, async: true
  alias Orbital.Link.{PassCapacity, PassExample, ContactCapacity, DownlinkLinkBudget}
  import PassExample

  defp integrated(decl, policy, geometry),
    do:
      PassCapacity.build(
        contact(),
        PassCapacity.prepare(decl, policy),
        geometry,
        source(),
        controls()
      )

  test "closed-form range crossings on an overhead circular pass choose the largest net volume" do
    r = 6878.0
    earth = 6378.0
    omega = :math.sqrt(398_600.4418 / r ** 3)

    geometry = fn t ->
      geometry(
        :math.sqrt(r * r + earth * earth - 2 * r * earth * :math.cos(omega * (t - 300))),
        45
      )
    end

    d = declaration()
    a = integrated(d, policy(), geometry)
    speeds = d.mode["symbol_rates_sps"]

    expected =
      Enum.map(speeds, fn speed ->
        cn0 = 3 + 10 * :math.log10(speed)

        range =
          299_792_458 / (4 * :math.pi() * d.frequency_hz) *
            :math.sqrt(
              d.transmit_power_w / (1.380649e-23 * 250 * 10 ** ((cn0 + d.line_loss_db) / 10))
            ) / 1000

        cosine = (r * r + earth * earth - range * range) / (2 * r * earth)
        half = min(300, :math.acos(max(-1, min(1, cosine))) / omega)
        {max(2 * half - 2, 0) * speed, speed, half}
      end)

    {bits, rate, half} = Enum.max(expected)
    assert a["symbol_rate_sps"] == rate
    assert_in_delta a["supported_bits"], bits, rate * 2 * 0.001
    [s] = a["segments"]
    assert_in_delta s["closure_start_s"], 300 - half, 0.001
    assert_in_delta s["ends_at_s"], 300 + half, 0.001
    assert :ok == PassCapacity.replay(a, PassCapacity.prepare(d, policy()), geometry)
    assert :ok == PassCapacity.validate_artifact(JSON.decode!(JSON.encode!(a)))
    assert {:ok, %{"status" => "pass"}} = Orbital.Artifact.Catalog.validate(a)
    refute PassCapacity.validate_artifact(Map.put(a, "supported_bits", bits + 10000)) == :ok
  end

  test "elevation, nulls, outages and acquisition apply independently per interval" do
    d = declaration()
    a = integrated(d, policy(), fn t -> geometry(100, if(t < 81 or t >= 99, do: 30, else: 0)) end)
    assert [first, second] = a["segments"]
    assert first["starts_at_s"] == 2
    assert_in_delta second["starts_at_s"], 101, 0.001
    assert_in_delta Enum.sum(a["elevation_dwell_s"]), 582, 0.002
    p = PassCapacity.prepare(put_in(d.ground.polarization, -1), policy())
    assert :polarization_null == PassCapacity.sample(p, geometry(100, 45))

    for {decl, pol, g} <- [
          {put_in(d.ground.polarization, -1), policy(), geometry(100, 40)},
          {d, policy(), geometry(100, 0)},
          {d, Map.put(policy(), "acquisition_s", 600), geometry(100, 40)},
          {d, policy(), geometry(1.0e7, 40)}
        ] do
      failed = integrated(decl, pol, fn _ -> g end)
      assert failed["supported_bits"] == 0 and failed["segments"] == []
      assert failed["symbol_rate_sps"] == hd(d.mode["symbol_rates_sps"])
    end

    assert_raise ArgumentError, fn ->
      PassCapacity.prepare(
        Map.put(d, :atmosphere, %Orbital.Link.Atmosphere{}),
        Map.put(policy(), "minimum_elevation_deg", 4)
      )
    end

    assert PassCapacity.weighted_exceedance_percent([1, 3], [10, 2]) == 4
  end

  test "sample agrees with the historical point calculation for matching inputs" do
    [old | _] =
      Path.expand(
        "../../../../orbital_campaign/test/fixtures/base_artifacts/downlink_link_budget.v1.json",
        __DIR__
      )
      |> File.read!()
      |> JSON.decode!()

    assert :ok == DownlinkLinkBudget.validate_artifact(old)
    tx = old["spacecraft_terminal"]
    rx = old["ground_terminal"]
    rf = old["rf_link"]

    d = %{
      declaration()
      | frequency_hz: rf["carrier_frequency"]["value"],
        transmit_power_w: tx["transmit_power"]["value"],
        line_loss_db: rf["explicit_losses"]["value"],
        noise: {:fixed, rx["system_noise_temperature"]["value"]}
    }

    d =
      put_in(
        d.spacecraft.pattern,
        Orbital.Link.Antenna.isotropic(tx["transmit_antenna_gain"]["value"])
      )

    d =
      put_in(
        d.ground.pattern,
        Orbital.Link.Antenna.isotropic(rx["receive_antenna_gain"]["value"])
      )

    p = PassCapacity.prepare(d, policy())
    g = geometry(old["geometry"]["slant_range"]["value"], old["geometry"]["elevation"]["value"])
    assert {:ok, cn0} = PassCapacity.sample(p, g)
    assert cn0 == old["derived"]["c_n0_db_hz"]
    a = integrated(d, policy(), fn _ -> g end)
    c = Map.merge(contact(), %{"downlink_link_budget" => old, "downlink_pass_capacity" => a})
    assert ContactCapacity.supported_volume_mb(c) == a["supported_bits"] / 8.0e6

    assert_raise ArgumentError, fn ->
      ContactCapacity.supported_volume_mb(Map.put(c, "ends_at_s", 100.0))
    end

    assert_raise ArgumentError, fn ->
      ContactCapacity.supported_volume_mb(Map.put(c, "downlink_pass_capacity", nil))
    end
  end

  test "one-clock optimization matches exhaustive run-length arithmetic over changing RF states" do
    :rand.seed(:exsss, {17, 19, 23})
    {:ok, frontier} = Orbital.Link.Transmission.prepare(declaration().mode, 5.0e6, 1)
    rows = Enum.map(0..2, &Orbital.Link.Transmission.row(frontier, &1))
    levels = [0 | Enum.map(rows, & &1.closure_c_n0_db_hz)]

    for _ <- 1..30 do
      trace = for _ <- 1..24, do: Enum.at(levels, :rand.uniform(4) - 1)
      sample = fn t -> {45, Enum.at(trace, min(trunc(t), 23))} end
      overhead = 0.25

      binding = %{"starts_at_s" => 0.0, "ends_at_s" => 24.0}
      policy = %{"acquisition_s" => overhead, "minimum_elevation_deg" => 5}
      controls = %{"max_step_s" => 1, "time_tolerance_s" => 1.0e-7}
      out = PassCapacity.Solver.integrate(sample, frontier, binding, policy, controls)

      assert out ===
               Orbital.Link.FrozenPassSolver.integrate(
                 sample,
                 frontier,
                 binding,
                 policy,
                 controls
               )

      all =
        for row <- rows do
          time =
            trace
            |> Enum.map(&(&1 >= row.closure_c_n0_db_hz))
            |> Enum.chunk_by(& &1)
            |> Enum.filter(&hd/1)
            |> Enum.map(&(length(&1) - overhead))
            |> Enum.sum()

          time * row.information_rate_bps
        end

      assert_in_delta out["supported_bits"], Enum.max(all), 24 * 4.0e6 * 1.0e-7
    end
  end

  test "signed pattern nulls split a pass and incur two acquisitions" do
    {:ok, cut} =
      Orbital.Link.Antenna.Table.from_csv(
        "theta_deg,gain_dbi\n0,5\n45,5\n90,-100\n135,5\n180,5\n"
      )

    d = put_in(declaration().spacecraft.pattern, cut)
    p = PassCapacity.prepare(d, policy())

    g = fn t ->
      theta = t * :math.pi() / 600
      %{geometry(500, 35) | los: {:math.sin(theta), 0, :math.cos(theta)}}
    end

    coarse = PassCapacity.build(contact(), p, g, source(), controls())
    dense = PassCapacity.build(contact(), p, g, source(), %{controls() | "max_step_s" => 0.05})
    {reference_bits, reference_clock} = PassExample.dense_capacity(p, g, 0.05)
    assert coarse["symbol_rate_sps"] == reference_clock
    assert_in_delta coarse["supported_bits"], reference_bits, 4 * reference_clock * 0.051
    assert length(coarse["segments"]) == 2
    assert length(dense["segments"]) == 2
    assert coarse["symbol_rate_sps"] == dense["symbol_rate_sps"]

    assert_in_delta coarse["supported_bits"],
                    dense["supported_bits"],
                    4 * coarse["symbol_rate_sps"] * 0.001

    assert coarse["configuration"]["spacecraft"]["pattern"]["sha256"] == cut.sha256
  end

  test "semantic validation rejects rehashed segment, rate, margin and owner edits" do
    a = integrated(declaration(), policy(), fn _ -> geometry(100, 45) end)

    for bad <- [
          put_in(a, ["segments", Access.at(0), "starts_at_s"], 0),
          Map.put(a, "symbol_rate_sps", 123),
          put_in(a, ["observed_margin_db", "minimum_at_s"], -1),
          put_in(a, ["configuration", "spacecraft", "spacecraft_id"], "other"),
          Map.put(a, "supported_bits", a["supported_bits"] + 1),
          Map.put(a, "elevation_dwell_s", [])
        ] do
      digest = Orbital.Artifact.Encoding.content_digest(Map.delete(bad, "id"))

      assert {:error, _} =
               PassCapacity.validate_artifact(
                 Map.put(bad, "id", "downlink_pass_capacity:" <> digest)
               )
    end
  end
end
