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

  # Candidate edits need the same validation as a save, but will usually be discarded.
  # Retain only the UI projection and keep full evidence for actual designs.
  def trials(assemblies, parts) do
    key = Store.key(parts)

    {hits, misses} =
      Enum.reduce(Enum.uniq(assemblies), {%{}, []}, fn a, {hits, misses} ->
        case Cache.lookup(:preview, {a, key}) do
          {:ok, value} -> {Map.put(hits, a, value), misses}
          :miss -> {hits, [a | misses]}
        end
      end)

    results =
      case misses do
        [] ->
          hits

        [a] ->
          Map.put(hits, a, trial(a, parts, key))

        _ ->
          # Resolve the snapshot once before starting independent candidate compiles.
          Store.snapshot(parts)
          workers = System.schedulers_online()

          misses
          |> Enum.chunk_every(ceil(length(misses) / workers))
          |> Task.async_stream(fn batch -> Enum.map(batch, &{&1, trial(&1, parts, key)}) end,
            max_concurrency: workers,
            timeout: :infinity
          )
          |> Enum.reduce(hits, fn {:ok, rows}, acc -> Map.merge(acc, Map.new(rows)) end)
      end

    Enum.map(assemblies, &Map.fetch!(results, &1))
  end

  defp trial(a, parts, catalog_key) do
    Cache.fetch(:preview, {a, catalog_key}, fn ->
      evaluate(a, parts, Conditions.defaults(), :trial)
      |> Map.drop(~w(evidence design conditions))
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
      compile_cached(key, fn ->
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

        case checked(fn -> Design.compile(doc, snapshot) end) do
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

          case checked(fn -> Design.instantiate(c, conds) end) do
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
  end

  defp compile_cached(:trial, fun), do: fun.()
  defp compile_cached(key, fun), do: Cache.fetch(:compile, key, fun)

  defp checked(fun) do
    fun.()
  rescue
    e in [ArgumentError, ArithmeticError] ->
      {:error, [Spec.issue("$.instances", Exception.message(e))]}
  end

  defp projection(a, parts, mass, result, issues) do
    lines = a["parts"]
    rows = if result, do: result.hardware["resources"], else: []
    models = Map.new(rows, &{&1["model"], &1["configuration"]})
    b = models["battery"] || %{}
    w = models["reaction_wheels"] || %{}
    g = b["generation"] || %{}
    power = if result, do: get_in(result.evidence, ~w(mode_loads modes standby power_load_w))

    {peak, issues} =
      case g do
        %{"panels" => panels, "solar_irradiance_w_m2" => flux, "bus_efficiency" => efficiency}
        when is_number(flux) and is_number(efficiency) ->
          input = Enum.sum_by(panels, &(&1["area_m2"] * &1["efficiency"] * flux))
          {min(input, g["max_array_input_w"] || input) * efficiency, issues}

        %{"panels" => _} ->
          {nil,
           [
             %{
               "severity" => "info",
               "path" => "$.resources",
               "message" => "No single array conversion or irradiance for the peak estimate."
             }
             | issues
           ]}

        _ ->
          {0, issues}
      end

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
        "solar_peak_w" => peak,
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
