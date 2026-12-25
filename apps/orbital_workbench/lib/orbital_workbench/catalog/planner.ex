defmodule OrbitalWorkbench.Catalog.Planner do
  @moduledoc "Compile current pins and project library hardware into editor budgets and immutable run inputs."
  alias OrbitalWorkbench.Catalog.{Cache, Intent, Store}
  alias OrbitalWorkbench.Missions.Conditions
  alias Orbital.MissionReference.Design
  alias Orbital.Components
  alias Orbital.Artifact.Spec

  def preview(a, parts) do
    Cache.fetch(:preview, {a, Store.key(parts)}, fn ->
      result = run(a, parts, Conditions.defaults())
      Map.drop(result, ~w(evidence design conditions))
    end)
  end

  def run(a, parts, settings) do
    key = {a, Store.key(parts)}

    Cache.fetch(:run, {key, settings}, fn ->
      case Enum.find_index(a["parts"], &(!parts[&1["component_id"]])) do
        nil ->
          evaluate(a, parts, settings, key)

        i ->
          projection(a, parts, nil, nil, [Spec.issue("$.instances[#{i}]", "Missing component")])
      end
    end)
  end

  defp evaluate(a, parts, settings, key) do
    {doc, units, notes} = Intent.document(a, parts)

    result =
      Cache.fetch(:compile, key, fn ->
        snapshot = Store.snapshot(parts)

        missing =
          for {line, i} <- Enum.with_index(a["parts"]),
              p = parts[line["component_id"]],
              not Enum.any?(p.bindings, &(&1["model"]["id"] != Components.Mass.model()["id"])),
              do:
                Spec.issue(
                  "$.instances[#{i}].bindings",
                  "#{p.name} has no selected behavior. Choose a model and its facts before launch."
                )

        case Design.compile(doc, snapshot) do
          {:ok, c} when missing == [] ->
            {:ok, c}

          {:ok, c} ->
            {:error, missing, c.mass_budget}

          {:error, errors} ->
            with {:ok, entries} <- Components.Design.resolve(doc, snapshot),
                 {:ok, b} <- Components.Mass.build(doc, snapshot, entries) do
              {:error, errors, b}
            else
              {:error, more} -> {:error, Enum.uniq(errors ++ more), nil}
            end
        end
      end)

    output =
      case result do
        {:error, issues, budget} ->
          projection(a, parts, budget, nil, issues ++ notes)

        {:ok, c} ->
          dod =
            Enum.find_value(a["parts"], fn l ->
              p = parts[l["component_id"]]

              case p.record["facts"]["max_depth_of_discharge"] do
                %{"value" => v, "unit" => "1"} when p.kind == "battery" ->
                  Intent.input(v, "1", Intent.origin(p, "max_depth_of_discharge"))

                _ ->
                  nil
              end
            end)

          conds = Conditions.document(c, settings, dod)

          case Design.instantiate(c, conds) do
            {:ok, r} ->
              projection(a, parts, c.mass_budget, r, notes)
              |> Map.merge(%{
                "design" => doc,
                "conditions" => conds,
                "evidence" => %{
                  "compilation" => c.evidence,
                  "mass_budget" => c.mass_budget,
                  "fidelity" => c.fidelity,
                  "study_binding" => r.evidence
                }
              })

            {:error, errors} ->
              projection(a, parts, c.mass_budget, nil, errors ++ notes)
          end
      end

    Map.put(output, "parameter_units", units)
  rescue
    e in [ArgumentError, ArithmeticError, MatchError, FunctionClauseError, KeyError, BadMapError] ->
      projection(a, parts, nil, nil, [Spec.issue("$.instances", Exception.message(e))])
  end

  defp projection(a, parts, mass, result, issues) do
    lines = a["parts"]
    rows = if result, do: result.hardware["resources"], else: []
    models = Map.new(rows, &{&1["model"], &1["configuration"]})
    b = models["battery"] || %{}
    w = models["reaction_wheels"] || %{}
    g = b["generation"] || %{}
    power = if result, do: get_in(result.evidence, ~w(mode_loads modes standby power_load_w))

    by_kind =
      if mass do
        kinds = Map.new(lines, &{&1["id"], parts[&1["component_id"]].kind})

        Enum.reduce(mass["equipment"], %{"structure" => a["bus"]["structure_mass_kg"]}, fn e, m ->
          Map.update(m, kinds[e["instance"]], e["basic_kg"], &(&1 + e["basic_kg"]))
        end)
      else
        %{}
      end

    issues =
      for issue <- issues do
        case Regex.run(~r/instances\[(\d+)\]/, issue["path"] || "") do
          [_, n] -> Map.put(issue, "line_id", Enum.at(lines, String.to_integer(n))["id"])
          _ -> issue
        end
      end

    %{
      "issues" => issues,
      "resource_models" => rows,
      "payloads" => if(result, do: result.hardware["payloads"], else: %{}),
      "budgets" => %{
        "targets" => a["targets"] || %{},
        "mass_kg" => get_in(mass, ~w(totals with_system_margin)) || 0,
        "mass_by_kind" => by_kind,
        "battery_capacity_wh" => b["capacity_wh"] || 0,
        "battery_usable_wh" => (b["capacity_wh"] || 0) - (b["reserve_wh"] || 0),
        "solar_peak_w" =>
          Enum.sum_by(
            g["panels"] || [],
            &(&1["area_m2"] * &1["efficiency"] * 1361 * g["bus_efficiency"])
          ),
        "steady_load_w" => power || 0,
        "wheel_count" => length(w["wheel_axes_body"] || []),
        "wheel_momentum_nms" => w["momentum_capacity_nms"] || []
      }
    }
  end

  def asset(config, result) do
    config
    |> Map.put("payloads", result["payloads"])
    |> Map.put("dry_mass_kg", result["budgets"]["mass_kg"])
    |> Map.update(
      "resource_budgets",
      %{"energy_wh" => result["budgets"]["battery_usable_wh"]},
      &Map.put(&1, "energy_wh", result["budgets"]["battery_usable_wh"])
    )
  end
end
