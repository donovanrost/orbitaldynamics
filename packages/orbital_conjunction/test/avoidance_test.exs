Code.require_file("../dev/avoidance_fixture.exs", __DIR__)

defmodule Orbital.Conjunction.AvoidanceTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction.Avoidance
  alias Avoidance.{Arc, Sensitivity, Verify, ReportSpec}
  alias Orbital.Astro.{Propagators.Numerical, StateCovariance}
  alias Orbital.Foundation.{Matrix, Epoch, Vector3}
  @dir {0, 1, 0}
  @selectors for k <- [:dv_1, :dv_2, :dv_3], do: {:maneuver, :avoid, k}

  defp row(input) do
    assert {:ok, r} = Avoidance.run(input)
    assert {:ok, _} = ReportSpec.validate(r)
    assert {:ok, _} = ReportSpec.validate(:json.decode(JSON.encode!(r)))
    hd(r["frontiers"])
  end

  test "verified Pc bracket, direct full-coast covariance replay and deterministic finite comparison" do
    opts = Map.put(AvoidanceFixture.input(), :thrust_n, 1)
    r = row(opts)
    assert r["status"] == "feasible"
    assert r["fail"]["pc"] > 1.0e-5
    assert r["pass"]["pc"] <= 1.0e-5
    assert r["pass"]["dv_m_s"] / r["fail"]["dv_m_s"] < 1.0011
    assert r["finite"]["status"] == "evaluated"
    assert_in_delta r["finite"]["impulsive_clean_pc"], r["finite"]["point"]["pc"], 1.0e-10
    assert r["finite"]["impulsive_clean_pc"] < r["pass"]["pc"]
    assert hd(r["impacts"])["approximate_time_shift_s"] > 0
    assert r["evidence"]["max_probability"]["probability"] >= r["pass"]["pc"]
    c = Avoidance.prepare(opts)
    epoch = Sensitivity.epoch(c, hd(c.burns_s))

    for factor <- [0.999, 1.001] do
      dv = r["pass"]["dv_m_s"] * factor
      burn = Sensitivity.burn(c, epoch, @dir, dv)
      prior = Sensitivity.prior(burn, c.gates)
      {:inertial, p} = opts.primary_covariance
      matrix = Enum.map(p, &(&1 ++ [0, 0, 0])) ++ Enum.map(prior, &(Matrix.zeros(6) ++ &1))

      {:ok, seed} =
        StateCovariance.new(c.scenario.initial_state, {:covariance, matrix}, @selectors)

      scenario = %{c.scenario | maneuvers: [burn]}
      {point, e, _} = Verify.trial(c, epoch, @dir, dv, c.scenario.duration_s)

      {:ok, replay} =
        Numerical.propagate_covariance(scenario, c.forces, c.integrator, seed,
          times: [point.time_s]
        )

      [state] = replay.trajectory.states

      cp =
        StateCovariance.matrix(hd(replay.covariances))
        |> Enum.take(6)
        |> Enum.map(&Enum.take(&1, 6))

      verified = Arc.assess(%{e | p: state, cp: cp}, c.radius_km)
      assert abs(verified.linear_tca_offset_s) < 1.0e-6
      assert_in_delta point.pc, verified.probability, 2.0e-9
      assert verified.probability <= 1.0e-5 == factor > 1
    end
  end

  test "optional 3D review gates the baseline and the verified nominal crossing" do
    input = AvoidanceFixture.input() |> Map.put(:pc3d, true) |> Map.put(:max_half_width_s, 1.0e-5)
    assert {:error, :invalid_pc3d} = Avoidance.run(%{input | threshold: {:miss_km, 0.1}})
    blocked = row(input)
    assert blocked["status"] == "review"
    assert "pc3d_exceeded" in blocked["evidence"]["review_reasons"]
    assert blocked["pass"]["pc"] <= 1.0e-5 and blocked["evidence"]["pc3d"]["nc"] > 1.0e-5

    clear = row(%{input | threshold: {:pc, 0.05}})
    assert clear["status"] == "already_clear"
    assert clear["evidence"]["pc3d"]["trigger"] == ["long_encounter"]
    assert clear["evidence"]["review_reasons"] == []

    limited = row(%{input | threshold: {:pc, 0.05}, pc3d: [max_evaluations: 1]})
    assert limited["status"] == "review"
    assert limited["evidence"]["pc3d"]["status"] == "unconverged"
    assert "long_encounter" in limited["evidence"]["review_reasons"]
  end

  test "integer-revolution leads, local transition and first-order miss" do
    opts = AvoidanceFixture.input(10)
    opts = %{opts | burns_s: Enum.map([0, 5, 9], &Enum.at(opts.burns_s, &1))}
    assert {:ok, r} = Avoidance.run(opts)
    [x, y, z] = Enum.map(r["epochs"], & &1["minimum"]["dv_m_s"])
    assert is_number(z) and x < y and y < z
    c = Avoidance.prepare(opts)

    for t <- c.burns_s do
      epoch = Sensitivity.epoch(c, t)
      burn = %{Sensitivity.burn(c, epoch, @dir, 0) | isp_s: nil}

      {:ok, result} =
        Numerical.propagate_variational_at(
          %{c.scenario | maneuvers: [burn]},
          c.forces,
          c.integrator,
          [c.nominal.time_s],
          parameters: @selectors
        )

      columns =
        hd(result.stm) |> Enum.chunk_every(9) |> Enum.take(3) |> Enum.map(&Enum.drop(&1, 6))

      for {a, b} <- Enum.zip(List.flatten(columns), List.flatten(epoch.columns)),
          do: assert_in_delta(a, b, 0.02)

      for dir <- [@dir, {1, 0, 0}, {0, 0, 1}] do
        estimate = Sensitivity.evaluate(Sensitivity.ray(c, epoch, dir), 0.5)
        {point, _, _} = Verify.trial(c, epoch, dir, 0.5, c.scenario.duration_s)
        assert_in_delta estimate.miss_km, point.miss_km, max(0.005, 0.01 * point.miss_km)
      end
    end
  end

  test "selection statuses distinguish constraints, exhaustion, and review" do
    opts = AvoidanceFixture.input()
    assert row(%{opts | threshold: {:pc, 0.1}})["status"] == "already_clear"
    assert row(%{opts | grid_m_s: [0.02, 0.1]})["status"] == "lower_bound_feasible"
    assert row(Map.put(opts, :blackouts_s, [{100, 101}]))["reason"] == "blackout"
    assert row(Map.put(opts, :earliest_s, 101))["status"] == "excluded"
    assert row(%{opts | grid_m_s: [1000]})["status"] == "infeasible"

    assert %{"status" => "infeasible", "reason" => "domain_exhausted"} =
             row(%{opts | grid_m_s: [0.001]})

    assert %{"status" => "infeasible", "reason" => "propellant_limit"} =
             row(%{opts | grid_m_s: [0.001, 1000]})

    assert %{"status" => "unresolved", "reason" => "budget"} = row(Map.put(opts, :max_trials, 1))
    assert row(Map.put(opts, :thrust_n, 0.0001))["finite"]["status"] == "unavailable"
    short = Map.put(opts, :max_half_width_s, 0.001)
    assert row(short)["status"] == "review"
    assert row(%{short | threshold: {:miss_km, 0.15}})["status"] == "feasible"
    assert {:error, :evaluation_budget} = Avoidance.run(Map.put(opts, :max_samples, 1))
    assert {:error, :invalid_candidates} = Avoidance.run(%{opts | directions: [{0, 2, 0}]})
    assert {:error, :invalid_encounter_window} = Avoidance.run(%{opts | reference_s: 0})
    assert {:error, :invalid_covariance} = Avoidance.run(%{opts | secondary_covariance: nil})
    assert {:error, _} = Avoidance.run(%{})

    p = %{
      npd: %{primary: true},
      remediated?: true,
      offset_variation: %{status: :unavailable, reason: :all_underflow}
    }

    assert Verify.reasons(p, 10) == [:npd, :remediated, :variation_unavailable, :all_underflow]

    p = %{
      p
      | npd: %{},
        remediated?: false,
        offset_variation: %{status: :converged, exceeds_boundary?: true, half_width_s: 11}
    }

    assert Verify.reasons(p, 10) == [:variation_exceeded, :long_encounter]
  end

  test "decoded two-body reconstruction preserves the encounter" do
    bytes =
      File.read!("test/fixtures/cara/messages.json.gz")
      |> :zlib.gunzip()
      |> JSON.decode!()
      |> Enum.sort()
      |> hd()
      |> elem(1)

    {:ok, msg} = Orbital.Ccsds.Cdm.decode(bytes, profile: :producer)

    opts = %{
      cdm: msg,
      spacecraft: AvoidanceFixture.input().scenario.spacecraft,
      duration_s: 1400,
      reference_s: 1200,
      window_s: {1190, 1210},
      threshold: {:miss_km, 0.0001},
      burns_s: [10],
      directions: [@dir],
      grid_m_s: [0.01, 0.2],
      radius_km: 0.01,
      isp_s: 300
    }

    assert {:ok, r} = Avoidance.run(opts)
    assert r["inputs"]["reconstruction"] == "two_body"
    assert r["inputs"]["cdm_id"] == msg.header.message_id
    assert_in_delta r["baseline"]["time_s"], 1200, 0.1
    reconstructed = Avoidance.prepare(opts)

    owner =
      opts
      |> Map.drop([:spacecraft, :duration_s])
      |> Map.merge(%{
        scenario: reconstructed.scenario,
        primary_covariance: {:factor, reconstructed.pseed},
        forces: reconstructed.forces
      })

    assert {:ok, comparison} = Avoidance.run(owner)
    diff = comparison["inputs"]["scenario_minus_cdm"]
    assert Vector3.norm(List.to_tuple(diff["position_km"])) < 0.0001
    assert Vector3.norm(List.to_tuple(diff["velocity_km_s"])) < 1.0e-7
    assert {:error, :ambiguous_reconstruction} = Avoidance.run(Map.put(opts, :forces, []))
  end

  test "actual post-burn trajectory creates a catalog conflict without changing threshold feasibility" do
    opts = AvoidanceFixture.input()
    c = Avoidance.prepare(opts)
    {selected, post} = Avoidance.Search.run(c, Sensitivity.epoch(c, 100), @dir)
    assert post.tail.offset == elem(c.window_s, 1)
    stop = hd(c.impact_s)
    {_, _, full} = Verify.trial(c, Sensitivity.epoch(c, 100), @dir, selected.pass.dv_m_s, stop)

    assert Vector3.norm(
             Vector3.subtract(
               Arc.state(post, stop).position_km,
               Arc.state(full, stop).position_km
             )
           ) < 1.0e-5

    times = [100 | Enum.to_list(120..5700//30)] ++ [c.reference_s, c.reference_s + 30]

    states =
      for t <- times, into: <<>> do
        p = Arc.state(post, t)
        {x, y, z} = Vector3.add(p.position_km, {0, 0, t - c.reference_s})
        {u, v, w} = p.velocity_km_s

        <<x::little-float-64, y::little-float-64, z::little-float-64, u::little-float-64,
          v::little-float-64, w + 1::little-float-64>>
      end

    m = length(times)

    catalog = %{
      states: states,
      status: :binary.copy(<<0>>, m),
      ids: ["crossing"],
      shape: {1, m, 6},
      radius_km: 0.02,
      epochs: Enum.map(times, &Epoch.new!/1),
      frame: opts.secondary.frame
    }

    assert {:ok, r} = Avoidance.run(Map.put(opts, :catalog, catalog))
    assert r["catalog"]["nominal"]["status"] == "clear"
    assert hd(r["frontiers"])["screen"]["status"] == "conflict"
    assert hd(r["epochs"])["minimum"]
    refute hd(r["epochs"])["clear_minimum"]
    assert {:ok, _} = ReportSpec.validate(JSON.decode!(JSON.encode!(r)))
    assert {:error, _} = ReportSpec.validate(Map.put(r, "epochs", []))

    refute Map.has_key?(r["catalog"], "selection_sha256")
    selection = %{"policy_sha256" => "test"}
    bound = Map.put(catalog, :selection, selection)
    assert {:ok, with_selection} = Avoidance.run(Map.put(opts, :catalog, bound))

    assert with_selection["catalog"]["selection_sha256"] ==
             Orbital.Artifact.Encoding.content_digest(selection)

    assert Map.delete(with_selection["catalog"], "selection_sha256") == r["catalog"]

    assert {:error, :invalid_catalog} =
             Avoidance.run(Map.put(opts, :catalog, %{bound | selection: %{"invalid" => 1}}))

    # Replace the crossing intervals with distant one-sided states, keeping
    # the dense tile identical. Both screening and the input digest must change.
    for z <- [100, 200], reduce: r["catalog"]["breaks_sha256"] do
      previous ->
        pv = {{7000, 0, z}, {0, 7, 0}}
        records = for i <- (m - 3)..(m - 2), do: {i, true, [{0, pv, 1, pv}]}
        split = Map.put(catalog, :breaks, %{0 => records})
        assert {:ok, updated} = Avoidance.run(Map.put(opts, :catalog, split))
        assert hd(updated["frontiers"])["screen"]["status"] == "clear"
        assert updated["catalog"]["coverage_gaps"] == []
        assert updated["catalog"]["states_sha256"] == r["catalog"]["states_sha256"]
        digest = updated["catalog"]["breaks_sha256"]
        refute digest == previous
        digest
    end

    assert {:error, :catalog_coverage} =
             Avoidance.run(
               Map.put(opts, :catalog, %{catalog | epochs: [Epoch.new!(99) | tl(catalog.epochs)]})
             )
  end
end
