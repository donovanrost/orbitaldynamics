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
end
