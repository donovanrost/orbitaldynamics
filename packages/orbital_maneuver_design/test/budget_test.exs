defmodule Orbital.ManeuverDesign.BudgetTest do
  use ExUnit.Case, async: true
  alias Orbital.{Propulsion, ManeuverDesign}
  alias Orbital.ManeuverDesign.{Budget, BudgetSpec, Cases, Designs, Plan}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Components.Catalog

  setup_all do
    design =
      Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_design.json")
      |> File.read!()
      |> JSON.decode!()

    catalog = Catalog.load!()

    conditions =
      Application.app_dir(
        :orbital_components,
        "priv/examples/propulsion_spacecraft_conditions.json"
      )
      |> File.read!()
      |> JSON.decode!()

    {:ok, compiled} = Propulsion.compile(design, catalog)
    {:ok, %{system: s}} = Propulsion.instantiate(compiled, conditions)
    %{system: s, design: design, catalog: catalog, conditions: conditions}
  end

  defp allocation(values) do
    Map.merge(
      %{
        "source" => "mission allocation",
        "category" => "control",
        "phase" => "OP",
        "mode" => "bol"
      },
      values
    )
  end

  defp report(system, rows) do
    assert {:ok, r} = Budget.evaluate(system, rows)
    r
  end

  test "sequential closed forms, order and tiny allocations", %{system: s} do
    a = allocation(%{"delta_v_m_s" => 10})
    b = allocation(%{"mode" => "electric", "rate_m_s_per_year" => 2, "years" => 5})
    p = report(s, [a, a])
    single = report(s, [%{a | "delta_v_m_s" => 20}])
    assert_in_delta p["propellant_used_kg"], single["propellant_used_kg"], 1.0e-13
    ve = s.modes["bol"].isp_s * 9.80665
    expected = 50 * (1 - :math.exp(-20 / ve))
    assert_in_delta p["propellant_used_kg"], expected, 1.0e-12 * expected

    assert_in_delta p["remaining_delta_v_m_s"]["bol"],
                    ve * :math.log((50 - expected) / 45.2),
                    1.0e-10

    ab = report(s, [a, b])
    ba = report(s, [b, a])
    assert_in_delta ab["propellant_used_kg"], ba["propellant_used_kg"], 1.0e-13
    refute hd(ab["rows"])["propellant_used_kg"] == List.last(ba["rows"])["propellant_used_kg"]

    debit =
      allocation(%{
        "propellant_kg" => 1,
        "margin" => %{"kind" => "propellant_fraction", "value" => 1, "source" => "FDIR"}
      })

    assert report(s, [debit, a])["propellant_used_kg"] <
             report(s, [a, debit])["propellant_used_kg"]

    double =
      report(s, [
        Map.put(a, "margin", %{
          "kind" => "propellant_fraction",
          "value" => 1.0,
          "source" => "ESA EOP FDIR"
        })
      ])

    [row] = double["rows"]
    assert_in_delta row["propellant_used_kg"], 2 * 50 * (1 - :math.exp(-10 / ve)), 1.0e-13
    assert_in_delta row["margin_propellant_kg"], row["propellant_used_kg"] / 2, 1.0e-13
    assert row["margin_delta_v_m_s"] == 0
    tiny = report(s, [%{a | "delta_v_m_s" => 1.0e-14}])
    assert_in_delta tiny["propellant_used_kg"], 50 * 1.0e-14 / ve, 1.0e-28
    exhausted = report(s, [debit, allocation(%{"propellant_kg" => 5}), a])

    assert %{"status" => "fail", "failures" => [%{"entry_index" => 1, "shortfall_kg" => short}]} =
             exhausted

    assert_in_delta short, 2.2, 1.0e-12
    assert length(exhausted["rows"]) == 2
    assert BudgetSpec.issues(JSON.decode!(JSON.encode!(p))) == []
    assert BudgetSpec.issues(Map.put(p, "status", "fail")) != []
    assert BudgetSpec.issues(Map.put(p, "propellant_used_kg", 3)) != []
  end

  test "ESA Annex A phase masses from a reverse-derived starting load", %{
    catalog: c,
    design: d,
    conditions: conditions
  } do
    f = File.read!(Path.join(__DIR__, "fixtures/esa_eop_budget.json")) |> JSON.decode!()
    # The reference mission uses axial thrust with an explicit efficiency.
    [cluster | rest] = d["instances"]

    cluster = %{
      cluster
      | "quantity" => 8,
        "mounting" => List.duplicate(%{"axis_body" => [1, 0, 0]}, 8)
    }

    reserves =
      for {name, fraction} <- [{"residual", 0.01}, {"gauging", 0.02}],
          do: %{
            "name" => name,
            "basis" => "fraction_of_max_load",
            "value" => fraction,
            "source" => f["source"]
          }

    d =
      d
      |> Map.put("instances", [cluster | rest])
      |> update_in(
        ["parameters", "modes", "value"],
        &Map.new(&1, fn {k, v} -> {k, Map.put(v, "efficiency", f["propulsive_efficiency"])} end)
      )
      |> put_in(["parameters", "modes", "source", "basis"], f["source"])

    {:ok, preliminary} = Propulsion.compile(d, c)
    equipment = Enum.sum_by(preliminary.mass_budget["equipment"], & &1["basic_kg"])
    balance = f["dry_mass_kg"] - equipment
    assert balance >= 0

    d =
      d
      |> put_in(["mass", "allowances", Access.at(0), "value"], balance)
      |> put_in(
        ["mass", "allowances", Access.at(0), "source", "basis"],
        f["source"] <> "; published aggregate less installed synthetic catalog equipment."
      )

    conditions =
      conditions
      |> put_in(["initial_state", "loaded_kg", "value"], f["initial_loaded_kg"])
      |> put_in(["policy", "reserves", "value"], reserves)

    {:ok, compiled} = Propulsion.compile(d, c)
    {:ok, %{system: s}} = Propulsion.instantiate(compiled, conditions)
    assert s.dry_mass_kg == 730
    r = report(s, f["entries"])
    assert r["status"] == "pass"
    phases = Enum.group_by(r["rows"], & &1["phase"], & &1["propellant_used_kg"])

    for {phase, expected} <- [{"BOL", 12.973440715}, {"OP", 15.786182409}, {"EOL", 90.047401941}] do
      assert_in_delta Enum.sum(phases[phase]), expected, 1.0e-8
    end

    assert_in_delta r["usable_remaining_kg"], 0, 1.0e-10
    assert_in_delta 200 * 9.80665 * :math.log(765 / 736), 65.9 * 1.15, 0.02
  end

  test "catalog engine solves, replays and charges actual finite burns", %{system: s} do
    base = Cases.base()
    sc = Propulsion.spacecraft(s)
    base = %{base | scenario: %{base.scenario | spacecraft: sc}}
    engine = s.modes["bol"]

    {:ok, p} =
      Designs.raising(base, 6800, engine: engine, finite: true, averaged: false, departure: 300)

    {:ok, sol} = ManeuverDesign.solve(p)
    assert sol.plan["engine"]["system_digest"] == s.digest
    {:ok, burns} = Plan.replay(sol.plan, base.scenario.initial_state.frame)

    {:ok, arc} =
      Numerical.propagate(%{base.scenario | maneuvers: burns}, base.forces, base.integrator)

    entry = allocation(%{"plan" => sol.plan})
    r = report(s, [entry])
    assert r["status"] == "pass"

    for {row, b} <- Enum.zip(r["rows"], arc.assumptions.maneuvers) do
      assert_in_delta row["propellant_used_kg"], b.mass_before_kg - b.mass_after_kg, 1.0e-9

      assert_in_delta row["propellant_used_kg"],
                      b.duration_s * b.thrust_n / (b.isp_s * 9.80665),
                      1.0e-12

      assert hd(row["unit_checks"])["limits"]["minimum_impulse"] == "pass"
    end

    assert ManeuverDesign.PlanSpec.issues(put_in(sol.plan, ["engine", "mass_flow_kg_s"], 1)) != []
    assert {:error, {:duplicate_plan_burn, 1}} = Budget.evaluate(s, [entry, entry])

    durations = Enum.map(sol.plan["burns"], & &1["duration_s"])
    window = (Enum.max(durations) + Enum.sum(durations)) / (2 * 0.8)
    timed = report(s, [Map.put(entry, "window_s", window)])

    assert Enum.map(timed["rows"], &hd(&1["unit_checks"])["limits"]["duty_cycle"]) == [
             "pass",
             "fail"
           ]

    [first, last] = sol.plan["burns"]
    reversed = Map.put(sol.plan, "burns", [last, first])
    sorted = report(s, [Map.put(entry, "plan", reversed)])
    assert Enum.map(sorted["rows"], & &1["burn_id"]) == [first["id"], last["id"]]

    assert hd(sorted["rows"])["source"]["plan_sha256"] ==
             Orbital.Artifact.Encoding.content_digest(reversed)

    mismatch = put_in(entry, ["plan", "burns", Access.at(0), "thrust_n"], 0)
    assert {:error, {:duplicate_plan_burn, 1}} = Budget.evaluate(s, [entry, mismatch])
    prior = allocation(%{"propellant_kg" => 1})
    assert {:error, {:stale_finite_plan, 1}} = Budget.evaluate(s, [prior, mismatch])
    negative = put_in(mismatch, ["plan", "burns", Access.at(0), "propellant_used_kg"], -0.001)

    negative =
      put_in(negative, ["plan", "propellant_used_kg"], last["propellant_used_kg"] - 0.001)

    assert {:error, {:invalid_quantity, 1}} = Budget.evaluate(s, [prior, negative])

    assert {:error, {:plan_digest_mismatch, 0}} =
             Budget.evaluate(s, [Map.put(entry, "plan_sha256", "wrong")])

    assert {:error, {:plan_margin_unsupported, 0}} =
             Budget.evaluate(s, [Map.put(entry, "margin", nil)])

    duration = 0.001
    kg = engine.mass_flow_kg_s * duration
    dv = engine.isp_s * 9.80665 * :math.log(50 / (50 - kg)) / 1000

    short =
      Map.merge(first, %{
        "duration_s" => duration,
        "mass_after_kg" => 50 - kg,
        "propellant_used_kg" => kg,
        "delta_v_magnitude_km_s" => dv
      })

    plan =
      Map.merge(sol.plan, %{
        "burns" => [short],
        "propellant_used_kg" => kg,
        "total_delta_v_km_s" => dv
      })

    [short_row] = report(s, [Map.put(entry, "plan", plan)])["rows"]
    assert hd(short_row["unit_checks"])["limits"]["minimum_impulse"] == "fail"
    assert short_row["propellant_used_kg"] == kg

    for {rating, threshold, key} <- [
          {"minimum_impulse_ns", 1.0e9, "minimum_impulse"},
          {"max_firing_s", 0.001, "continuous_firing"},
          {"qualified_impulse_ns", 0.001, "qualified_impulse"}
        ] do
      limited =
        update_in(s.modes["bol"].units, &Enum.map(&1, fn u -> Map.put(u, rating, threshold) end))

      failed =
        report(limited, [
          entry,
          allocation(%{"propellant_kg" => 0.01}),
          allocation(%{"propellant_kg" => 10})
        ])

      assert length(failed["rows"]) == 4
      assert List.last(failed["failures"])["reason"] == "propellant_exhausted"
      assert hd(failed["failures"])["reason"] == "thruster_limit"
      assert hd(hd(failed["rows"])["unit_checks"])["limits"][key] == "fail"
    end

    assert {:error, {:stale_finite_plan, 1}} =
             Budget.evaluate(s, [allocation(%{"propellant_kg" => 1}), entry])

    assert {:error, {:engine_mismatch, 0}} = Budget.evaluate(s, [%{entry | "mode" => "op"}])

    assert hd(report(s, [Map.put(entry, "window_s", 1)])["failures"])["reason"] ==
             "thruster_limit"

    tiny_load = %{sc | dry_mass_kg: 49.999, propellant_mass_kg: 0.001}

    assert {:error, :propellant_exhausted} =
             Orbital.Astro.Propagators.ManeuverPlan.compile(%{
               base.scenario
               | spacecraft: tiny_load,
                 maneuvers: burns
             })

    {:ok, p} = Designs.raising(base, 6800, engine: engine, averaged: false)
    {:ok, sol} = ManeuverDesign.solve(p)

    impulsive =
      report(s, [allocation(%{"propellant_kg" => 0.2}), allocation(%{"plan" => sol.plan})])

    assert List.last(impulsive["rows"])["firing_basis"] == "inferred"
    assert List.last(impulsive["rows"])["plan_mass_offset_kg"] < 0
  end

  test "catalog-bound injection and a refused repricing preserve the held mass", %{
    system: default
  } do
    alias Orbital.ManeuverDesign.BudgetTransfer
    alias Orbital.Foundation.Vector3
    system = BudgetTransfer.system()
    assert system.floor_kg == 30 and system.usable_kg == 70
    {p, opts} = BudgetTransfer.problem(system)
    assert {:ok, solution} = ManeuverDesign.solve(p, opts)
    assert solution.plan["engine"]["system_digest"] == system.digest
    {pass, refuse} = BudgetTransfer.entries(solution.plan)
    assert {:error, {:engine_mismatch, 0}} = Budget.evaluate(default, pass)
    result = report(system, pass)
    assert result["status"] == "pass"
    [row] = result["rows"]
    r = 6569.4774
    apogee = 6378.1363 + 35_781.34857
    dv = :math.sqrt(p.mu / r) * (:math.sqrt(2 * apogee / (r + apogee)) - 1)
    fraction = 1 - :math.exp(-1000 * dv / (220 * :math.cos(:math.pi() / 18) * 9.80665))
    assert_in_delta row["total_delta_v_m_s"] / 1000, dv, 1.0e-8
    assert_in_delta row["propellant_used_kg"], 100 * fraction, 1.0e-6
    assert_in_delta row["propellant_used_kg"], solution.plan["propellant_used_kg"], 1.0e-9

    assert_in_delta hd(row["unit_checks"])["duration_s"],
                    100 * fraction * 220 * 9.80665 / 4,
                    0.001

    coast = :math.pi() * :math.sqrt(:math.pow((r + apogee) / 2, 3) / p.mu)
    {:ok, burns} = Plan.replay(solution.plan, p.scenario.initial_state.frame)

    assert {:ok, arc} =
             Numerical.propagate_at(%{p.scenario | maneuvers: burns}, p.forces, p.integrator, [
               coast
             ])

    assert_in_delta Vector3.norm(hd(arc.states).position_km), apogee, 1.0e-3

    refused = report(system, refuse)
    assert refused["reserves"] == result["reserves"]
    assert [%{"reason" => "propellant_exhausted", "entry_index" => 1}] = refused["failures"]
    [prior, rejected] = refused["rows"]
    assert rejected["mass_before_kg"] == 90 and rejected["mass_after_kg"] == 90
    assert rejected["unit_checks"] == [] and rejected["propellant_used_kg"] == 0
    assert rejected["usable_remaining_kg"] == prior["usable_remaining_kg"]
    assert rejected["cumulative_propellant_kg"] == 10
    assert_in_delta rejected["required_propellant_kg"], 90 * fraction, 1.0e-6
    assert report(system, refuse ++ pass ++ [nil]) === refused
    assert {:error, {:duplicate_plan_burn, 1}} = Budget.evaluate(system, pass ++ pass)
  end

  test "allocation admission, exhausted suffix and shared unit history", %{system: s} do
    mass = allocation(%{"propellant_kg" => s.usable_kg})
    assert report(s, [mass])["usable_remaining_kg"] == 0
    refuse = allocation(%{"propellant_kg" => 10})
    assert report(s, [refuse, nil]) === report(s, [refuse])
    malformed = allocation(%{"plan" => %{"burns" => [nil]}})
    assert report(s, [refuse, malformed]) === report(s, [refuse])
    assert {:error, {:invalid_plan, 0}} = Budget.evaluate(s, [malformed])
    assert {:error, {:invalid_entry, 0}} = Budget.evaluate(s, [Date.new!(2020, 1, 1)])
    assert {:error, :invalid_entries} = Budget.evaluate(s, nil)
    a = allocation(%{"count" => 2, "each_m_s" => 0.01, "window_s" => 1})

    for {bad, reason} <- [
          {nil, :invalid_entry},
          {Map.put(a, "mode", "unknown"), :unknown_mode},
          {Map.put(a, "window_s", 0), :invalid_duty_window},
          {Map.delete(a, "count"), :invalid_allocation},
          {Map.delete(a, "source"), :missing_allocation_source},
          {Map.put(a, "propellant_kg", 1), :ambiguous_allocation},
          {Map.put(a, "count", 1.5), :invalid_count},
          {Map.put(a, "each_m_s", -1), :invalid_quantity},
          {Map.put(a, "margin", true), :invalid_margin}
        ] do
      assert {:error, {^reason, 1}} = Budget.evaluate(s, [a, bad])
    end

    margin = fn entry, kind, value ->
      Map.put(entry, "margin", %{"kind" => kind, "value" => value, "source" => "policy"})
    end

    for bad <- [
          margin.(mass, "delta_v_fraction", 1),
          margin.(mass, "count_factor", 2),
          margin.(a, "count_factor", 0.9)
        ] do
      assert {:error, {:invalid_margin, 0}} = Budget.evaluate(s, [bad])
    end

    assert report(s, [margin.(a, "count_factor", 2)])["propellant_used_kg"] ==
             report(s, [margin.(a, "delta_v_fraction", 1)])["propellant_used_kg"]

    # Each firing lasts about 0.254 s, below the 0.32 s allowance only separately.
    separate = Map.put(a, "window_s", 0.4)
    assert report(s, [separate, separate])["status"] == "pass"
    r = report(s, [a, a, Map.put(a, "mode", "op")])
    assert r["status"] == "pass"
    [first, second, third] = Enum.map(r["rows"], &hd(&1["unit_checks"]))
    assert third["unit"] == first["unit"]

    assert third["cumulative_ns"] ==
             first["impulse_ns"] + second["impulse_ns"] + third["impulse_ns"]
  end

  test "roundoff permits only the tolerated excess and retains the refused shortfall", %{
    system: s
  } do
    system = %{s | usable_kg: 1.0, loaded_kg: 1.2}
    <<one::64>> = <<1.0::float>>

    for steps <- [0, 90, 91] do
      <<requested::float>> = <<one + steps::64>>
      r = report(system, [allocation(%{"propellant_kg" => requested})])

      if steps == 91 do
        assert [%{"shortfall_kg" => missing}] = r["failures"]
        assert missing == requested - 1
        assert r["usable_remaining_kg"] == 1 and r["propellant_used_kg"] == 0
      else
        assert r["status"] == "pass" and r["usable_remaining_kg"] == 0
      end
    end

    limit = Integer.pow(2, 53)

    for amount <- [limit, limit + 1] do
      [row] = report(s, [allocation(%{"propellant_kg" => amount})])["rows"]
      assert row["allocation"]["propellant_kg"] === amount
      assert row["required_propellant_kg"] === limit * 1.0
    end
  end

  test "range errors are indexed and an exhausted suffix is never charged", %{system: s} do
    assert {:error, :invalid_system} = Budget.evaluate(%{s | floor_kg: 0}, [])

    assert {:error, :invalid_system} =
             Budget.evaluate(%{s | floor_kg: 1.0e308, usable_kg: 1.0e308}, [])

    prior = allocation(%{"propellant_kg" => 0.1})
    refusal = allocation(%{"propellant_kg" => 10})

    for values <- [
          %{"count" => 2, "each_m_s" => 1.0e308},
          %{
            "delta_v_m_s" => 1.0e308,
            "margin" => %{"kind" => "delta_v_fraction", "value" => 2, "source" => "limit"}
          },
          %{
            "propellant_kg" => 1.0e308,
            "margin" => %{
              "kind" => "propellant_fraction",
              "value" => 1.0e308,
              "source" => "limit"
            }
          },
          %{"propellant_kg" => Integer.pow(2, 2048)}
        ] do
      bad = allocation(values)
      assert {:error, {:invalid_quantity, 1}} = Budget.evaluate(s, [prior, bad])
      assert report(s, [refusal, bad]) === report(s, [refusal])
    end
  end
end
