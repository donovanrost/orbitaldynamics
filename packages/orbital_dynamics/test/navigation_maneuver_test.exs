defmodule NavigationManeuverTest do
  use ExUnit.Case, async: false
  alias Orbital.Artifact.Encoding
  alias Orbital.Foundation.Epoch
  alias Orbital.ManeuverDesign.{Budget, Plan}
  alias NavigationManeuver, as: Replay
  @root Path.expand("../../../examples/navigation_maneuver_consumer/src", __DIR__)
  @flow 0.001854029478141688

  test "a recorded navigation prefix alone drives the solve and ordered budget" do
    jobs = Replay.inputs()
    results = Enum.map(jobs, &Replay.run/1)
    verify(jobs, results)
    [job | _] = jobs
    [first | _] = results
    assert Replay.run(job) === first

    assert {:error, {:plan_digest_mismatch, 1}} =
             Budget.evaluate(
               job.system,
               Replay.entries(job, first.plan, String.duplicate("0", 64))
             )
  end

  @tag :integration
  test "changed placement and loss of the exhausted result preserve ordered evidence" do
    jobs = Replay.inputs()

    results =
      OrbitalDynamics.ReplayWorkers.check(
        Replay,
        jobs,
        [:orbital_estimation, :orbital_maneuver_design, :orbital_propulsion, :orbital_astro],
        [NavigationReplay]
      )

    verify(jobs, results)
  end

  defp verify(jobs, results) do
    [["v1", "bol", system] | trace] =
      File.stream!(Path.join(@root, "trace.txt")) |> Enum.map(&String.split/1)

    assert length(jobs) == length(results)

    epochs =
      for line <- File.stream!(Path.join(@root, "epochs.txt")), into: %{} do
        [gps, utc, tdb, fs] = String.split(line) |> Enum.map(&String.to_integer/1)
        assert Epoch.convert!(Epoch.new!(utc, :utc), :gps) == Epoch.new!(gps, :gps)
        ns = gps * 1_000_000_000
        assert Replay.epoch(ns) == Epoch.new!(tdb, fs, :tdb)
        {ns, Replay.epoch(ns)}
      end

    assert Enum.map(Enum.chunk_by(trace, &hd/1), &hd(hd(&1))) == Enum.map(jobs, & &1.name)

    errors =
      for {job, result} <- Enum.zip(jobs, results) do
        assert job.system.digest == system
        assert result.input == Replay.digest(job)
        assert result.digest == Replay.digest(Map.delete(result, :digest))
        name = job.name
        assert result.name == name

        [[^name, "gate", count, sample, expiry, now, gate] | rows] =
          Enum.filter(trace, &(hd(&1) == name))

        assert length(result.rows) == length(job.events) and
                 length(result.rows) == String.to_integer(count)

        assert job.now == String.to_integer(now) and result.gate == gate
        e = result.estimate

        navigation =
          if e do
            assert e.source == :recorded_estimate
            assert e.t == String.to_integer(sample) and e.expiry == String.to_integer(expiry)
            assert Map.drop(e, [:source, :expiry]) == List.last(result.rows).estimate

            expected =
              File.stream!(Path.join(@root, "../../navigation_replay_consumer/src/expected.txt"))
              |> Enum.find(&String.starts_with?(&1, "expiry #{length(result.rows) - 1} "))
              |> String.split()

            [last, a, r, m | values] = Enum.drop(expected, 13)

            assert [e.last, e.accepted, e.rejected, e.missing] ==
                     Enum.map([last, a, r, m], &String.to_integer/1)

            assert [to_string(e.valid), e.outcome] == Enum.slice(expected, 9, 2)
            {x, l} = Enum.split(Enum.map(values, &number/1), 6)

            for {row, i} <- Enum.with_index(e.l) do
              ref = Enum.slice(l, div(i * (i + 1), 2), i + 1)
              sigma = :math.sqrt(Enum.sum_by(ref, &(&1 * &1)))
              assert_in_delta Enum.at(e.x, i), Enum.at(x, i), sigma * 1.0e-6

              factor =
                for {v, w} <- Enum.zip(row, ref) do
                  assert_in_delta v, w, sigma * 1.0e-6
                  abs(v - w) / sigma
                end

              [
                state_sigma: abs(Enum.at(e.x, i) - Enum.at(x, i)) / sigma,
                factor_sigma: Enum.max(factor)
              ]
            end
          else
            assert {sample, expiry, gate} == {"0", "0", "missing"}
            []
          end

        maneuver =
          if gate == "valid" do
            assert e.valid and e.t == job.now and job.now <= e.expiry
            time = Map.fetch!(epochs, e.t)
            verify_solve(job, result, rows, time)
          else
            assert {rows, result.attempts, result.plan, result.report} == {[], [], nil, nil}
            []
          end

        [navigation, maneuver]
      end

    errors
    |> List.flatten()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Map.new(fn {field, values} -> {field, Enum.max(values)} end)
    |> IO.inspect(label: "Maximum absolute differences from Rust replay")
  end

  defp number(s) do
    {x, ""} = Float.parse(s)
    x
  end

  defp verify_solve(job, result, [[_, status, n] | rows], time) do
    {trials, budget} = Enum.split(rows, String.to_integer(n))
    assert length(result.history) == String.to_integer(n)
    assert result.attempts == Enum.map(result.history, & &1.controls)

    assert length(trials) == length(result.history)

    errors =
      for {h, trial} <- Enum.zip(result.history, trials) do
        [_, "trial", u, residual, slope] = trial
        assert h.active_bounds == []
        assert_in_delta hd(h.controls), number(u), 2.0e-5 / abs(number(slope))
        assert_in_delta hd(h.residuals), number(residual), 2.0e-5

        [
          residual_km: abs(hd(h.residuals) - number(residual)),
          control_tolerances: abs((hd(h.controls) - number(u)) * number(slope)) / 1.0e-5
        ]
      end

    case status do
      "bound_stall" ->
        assert result.status == {:bound_stall, [["raise", :dv_2]]}
        assert List.last(result.history).controls == [0.1]
        assert {budget, result.plan, result.report} == {[], nil, nil}
        errors

      "converged" ->
        assert result.status == :converged and result.evaluations == length(trials)
        p = result.plan
        assert result.plan_digest == Encoding.content_digest(p)
        assert p["provenance"]["scenario_id"] == "recorded_estimate"
        assert p["engine"]["system_digest"] == job.system.digest
        assert p["engine"]["mode"] == "bol"

        assert [
                 %{
                   "quantity" => "radius",
                   "at" => 900,
                   "target" => 6800.0,
                   "residual" => residual
                 }
               ] = p["goals"]

        assert abs(residual) <= 1.0e-5
        {:ok, [burn]} = Plan.replay(p, Orbital.Foundation.Frame.earth_inertial_j2000())
        assert burn.epoch == time
        [b] = p["burns"]
        assert b["mass_before_kg"] == 100 and b["frame"] == "rtn"
        assert b["delta_v_km_s"] == [0.0, hd(List.last(result.history).controls), 0.0]
        [row] = budget
        [errors, verify_budget(job, result, row, b)]
    end
  end

  defp verify_budget(job, result, [_, status | values], burn) do
    [before, required, charged, usable, duration, shortfall, speed] = Enum.map(values, &number/1)
    b = result.report
    assert result.report_digest == Encoding.content_digest(b)

    assert b["catalog_sha256"] ==
             "4b0d51d693127d046251238a45d234413ed0210e8f4500573de5698f3ba4eae7"

    assert b["system_digest"] == job.system.digest
    assert [%{"mass_kg" => 1.0}] = b["reserves"]
    [prior, row] = b["rows"]
    assert prior["propellant_used_kg"] == job.prior and prior["status"] == "pass"
    assert row["source"]["plan_sha256"] == result.plan_digest
    assert row["source"]["problem_fingerprint"] == result.plan["problem_fingerprint"]
    assert row["burn_id"] == burn["id"]
    assert row["mass_before_kg"] == before and before == prior["mass_after_kg"]
    assert row["plan_mass_offset_kg"] == before - burn["mass_before_kg"]
    assert row["status"] == b["status"]
    assert b["status"] == if(status == "pass", do: "pass", else: "fail")
    assert row["total_delta_v_m_s"] == burn["delta_v_magnitude_km_s"] * 1000
    assert_in_delta row["required_propellant_kg"], required, 1.0e-6
    assert_in_delta row["propellant_used_kg"], charged, 1.0e-6
    assert_in_delta b["usable_remaining_kg"], usable, 1.0e-6
    assert_in_delta b["propellant_used_kg"], job.prior + charged, 1.0e-6

    assert_in_delta burn["propellant_used_kg"] * before / 100,
                    row["required_propellant_kg"],
                    1.0e-9

    if status == "exhausted" do
      assert [%{"reason" => "propellant_exhausted", "entry_index" => 1} = failure] = b["failures"]
      assert_in_delta failure["shortfall_kg"], shortfall, 1.0e-6
      assert_in_delta failure["shortfall_m_s"], speed, 1.0e-4
      assert row["unit_checks"] == [] and row["propellant_used_kg"] == 0.0
      assert row["mass_after_kg"] == before
    else
      duty = if status == "duty", do: "fail", else: "unevaluated"

      assert b["failures"] ==
               if(status == "duty",
                 do: [%{"reason" => "thruster_limit", "entry_index" => 1}],
                 else: []
               )

      assert length(row["unit_checks"]) == 4

      for check <- row["unit_checks"] do
        assert_in_delta check["duration_s"], duration, 1.0e-6 / @flow

        assert check["limits"] == %{
                 "duty_cycle" => duty,
                 "continuous_firing" => "unevaluated",
                 "minimum_impulse" => "unevaluated",
                 "qualified_impulse" => "pass"
               }
      end
    end

    failure = List.first(b["failures"], %{})

    mass_errors = [
      row["required_propellant_kg"] - required,
      row["propellant_used_kg"] - charged,
      b["usable_remaining_kg"] - usable,
      b["propellant_used_kg"] - (job.prior + charged),
      Map.get(failure, "shortfall_kg", 0.0) - shortfall
    ]

    [
      mass_kg: Enum.max(Enum.map(mass_errors, &abs/1)),
      shortfall_m_s: abs(Map.get(failure, "shortfall_m_s", 0.0) - speed)
    ]
  end
end
