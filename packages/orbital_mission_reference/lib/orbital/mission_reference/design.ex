defmodule Orbital.MissionReference.Design do
  @moduledoc "Compile a versioned spacecraft design into reference planner resource rows and payloads."
  alias Orbital.Artifact.{Dataset, Spec}

  alias Orbital.Components.{
    Compilation,
    Design,
    Fidelity,
    FidelityDeclaration,
    Mass,
    OperatingConditions
  }

  alias Orbital.MissionAnalysis.Resource.{
    Battery,
    DataStorage,
    ReactionWheels,
    Thermal,
    ThermalNetwork
  }

  alias Orbital.MissionReference.Design.{ArrayDrive, Inputs, Power}
  alias Orbital.MissionAnalysis.Models.Registry

  @battery "mission_analysis.resource.battery"
  @panel "mission_analysis.resource_generation.solar_array"
  @wheel "mission_analysis.resource.reaction_wheels"
  defp payload_models do
    Registry.models()
    |> Map.values()
    |> Enum.uniq()
    |> Enum.filter(&function_exported?(&1, :fidelity_declaration, 0))
    |> Enum.sort()
  end

  @doc "Component fidelity declarations for the variants supported by this compiler."
  def fidelity_declarations do
    Enum.map(
      [
        Battery,
        DataStorage,
        ThermalNetwork,
        Orbital.MissionAnalysis.Resource.Generation.SolarArray,
        ReactionWheels
      ] ++ payload_models(),
      & &1.fidelity_declaration()
    ) ++
      Orbital.MissionAnalysis.Resource.Generation.SolarArray.rated_declarations() ++
      [
        Battery.rated_fidelity_declaration(),
        Power.fidelity_declaration(),
        ArrayDrive.fidelity_declaration(),
        Orbital.Components.ElectricalLoad.fidelity_declaration(),
        Mass.fidelity_declaration()
      ]
  end

  @doc "All component declarations, including standalone configuration builders and propulsion."
  def declared_variants do
    fidelity_declarations() ++
      [__MODULE__.Cell.fidelity_declaration(), __MODULE__.SolarCell.fidelity_declaration()] ++
      Orbital.Propulsion.fidelity_declarations()
  end

  defp targets, do: Map.new(fidelity_declarations(), &{&1["model"], &1})

  @thermal %{
    "heat_capacity_j_k" => "J/K",
    "conductance_w_k" => "W/K",
    "minimum_temperature_k" => "K",
    "maximum_temperature_k" => "K"
  }

  def compile(
        design,
        %{
          dataset: %Dataset{kind: "component.catalog", members: [_ | _]} = dataset,
          bindings: bindings,
          records: records
        } = snapshot
      )
      when is_map(bindings) and is_map(records) do
    with [] <- conditions_in_design(design),
         {:ok, _} <- Dataset.from_map(Dataset.to_map(dataset)),
         {:ok, entries} <- Design.resolve(design, snapshot),
         targets = targets(),
         [] <- selection_issues(entries, snapshot, targets) do
      assemble(design, snapshot, entries, targets)
    else
      {:error, :invalid_dataset} -> {:error, [Spec.issue("$.catalog", "invalid catalog dataset")]}
      {:error, _} = error -> error
      issues -> {:error, issues}
    end
  catch
    {:invalid_design, issue} -> {:error, [issue]}
  end

  def compile(_, _),
    do: {:error, [Spec.issue("$.catalog", "expected a verified catalog snapshot")]}

  defp conditions_in_design(%{"parameters" => params}) when is_map(params) do
    for key <- Map.keys(params),
        key in Orbital.MissionReference.Design.Conditions.names(),
        do:
          OperatingConditions.problem(
            "$.parameters.#{key}",
            "condition_in_design",
            "study input belongs in operating conditions"
          )
  end

  defp conditions_in_design(_), do: []

  defp selection_issues(entries, snapshot, targets) do
    fields =
      Enum.flat_map(entries, fn e ->
        kind = snapshot.records[e.record_key]["kind"]
        FidelityDeclaration.selection_issues(targets[e.binding["model"]], e.binding, kind, e.path)
      end)

    mounts =
      entries
      |> Enum.group_by(& &1.index)
      |> Enum.flat_map(fn {i, group} ->
        instance = hd(group).instance
        models = Enum.map(group, & &1.binding["model"]["id"])

        keys =
          for {model, key} <- [{@wheel, "axis_body"}, {@panel, "normal_body"}],
              model in models,
              do: key

        mounting = instance["mounting"]

        valid =
          cond do
            ArrayDrive.id() in models ->
              keys == [] and instance["quantity"] == 1 and match?([%{"joints" => _}], mounting) and
                map_size(hd(mounting)) == 1 and
                Enum.all?(hd(mounting)["joints"], &unit_vector?(&1["axis_body"]))

            keys == [] ->
              not Map.has_key?(instance, "mounting")

            true ->
              is_list(mounting) and length(mounting) == instance["quantity"] and
                Enum.all?(mounting, fn m ->
                  vectors = if @panel in models, do: Map.delete(m, "drive"), else: m

                  Enum.sort(Map.keys(vectors)) == Enum.sort(keys) and
                    Enum.all?(Map.values(vectors), &unit_vector?/1)
                end)
          end

        duplicates =
          if Enum.uniq(models) == models,
            do: [],
            else: [Spec.issue("$.instances[#{i}].bindings", "only one binding per target model")]

        if valid,
          do: duplicates,
          else: [
            Spec.issue(
              "$.instances[#{i}].mounting",
              "expected exactly the required unit directions per installed unit"
            )
            | duplicates
          ]
      end)

    missing_ratings =
      for e <- entries,
          e.binding["model"] == %{"id" => @battery, "variant" => "rate_limited_energy_balance_v2"},
          not Enum.any?(
            ~w(max_charge_terminal_w max_discharge_terminal_w),
            &Map.has_key?(e.values, &1)
          ),
          do:
            Spec.issue(e.path, "rate-limited battery requires at least one terminal power rating")

    fields ++ mounts ++ missing_ratings
  end

  defp unit_vector?(v),
    do:
      Enum.all?(v, &(abs(&1) <= 1.0000000001)) and
        abs(:math.sqrt(Enum.sum_by(v, &(&1 * &1))) - 1) <= 1.0e-10

  defp assemble(design, snapshot, entries, targets) do
    grouped = Enum.group_by(entries, & &1.binding["model"]["id"])
    batteries = Map.get(grouped, @battery, [])

    panels =
      for e <- Map.get(grouped, @panel, []),
          do:
            Map.put(
              e,
              :efficiency_fact,
              snapshot.records[e.record_key]["facts"][
                e.binding["parameters"]["efficiency"]["fact"]
              ]
            )

    panels = ArrayDrive.attach(panels, Map.get(grouped, ArrayDrive.id(), []))
    wheels = Map.get(grouped, @wheel, [])
    payloads = for model <- payload_models(), entries = grouped[model.id()], do: {model, entries}
    recorders = Map.get(grouped, DataStorage.id(), [])
    conditioners = Map.get(grouped, Power.id(), [])
    params = design["parameters"]

    checks =
      [
        {length(Enum.uniq_by(batteries, & &1.pin)) <= 1, "battery packs must share one binding"},
        {panels == [] or batteries != [], "solar generation requires a battery"},
        {count(conditioners) <= 1, "at most one power conditioner supported"},
        {conditioners == [] or panels != [],
         "power conditioner requires installed panels and battery"},
        {count(recorders) <= 1, "at most one recorder supported"},
        {count(panels) <= 32, "at most 32 panels supported"},
        {count(wheels) == 0 or count(wheels) >= 3, "at least three wheels required"}
      ] ++
        for {model, entries} <- payloads,
            do: {count(entries) <= 1, "at most one #{Registry.short(model)} payload supported"}

    issues = for {false, reason} <- checks, do: Spec.issue("$.instances", reason)

    if issues == [] do
      rows =
        [
          battery_row(batteries, panels, List.first(conditioners), params),
          wheel_row(wheels, params),
          thermal_row(params),
          network_row(Map.get(grouped, ThermalNetwork.id(), []), params),
          recorder_row(recorders, params)
        ]
        |> Enum.reject(&is_nil/1)

      finish(design, snapshot, entries, rows, payloads(payloads, params), targets)
    else
      {:error, issues}
    end
  end

  defp battery_row([], _, _, _), do: nil

  defp battery_row([first | _] = entries, panels, conditioner, params),
    do: row("battery", "battery", battery(entries, panels, conditioner, params), first.path)

  defp recorder_row([], _), do: nil

  defp recorder_row([entry], _) do
    {capacity, config} = Map.pop!(facts(entry), "usable_capacity_bit")
    row("recorder", "data_storage", Map.put(config, "capacity_bit", capacity), entry.path)
  end

  defp wheel_row([], _), do: nil

  defp wheel_row([first | _] = entries, params),
    do: row("wheels", "reaction_wheels", wheels(entries, params), first.path)

  defp network_row([], _), do: nil

  defp network_row(entries, params) do
    nodes =
      for e <- entries, i <- 1..e.instance["quantity"] do
        id = e.instance["id"]
        name = if e.instance["quantity"] == 1, do: id, else: "#{id}_#{i}"

        %{
          "id" =>
            Inputs.derived(name, "thermal_instance", [
              "$.instances[#{e.index}].id",
              "$.instances[#{e.index}].quantity"
            ]),
          "heat_capacity_j_k" => Inputs.fact(e, "heat_capacity_j_k", i),
          "survival" => [Inputs.fact(e, "survival_min_k", i), Inputs.fact(e, "survival_max_k", i)],
          "operating" => [
            Inputs.fact(e, "operating_min_k", i),
            Inputs.fact(e, "operating_max_k", i)
          ]
        }
      end

    config =
      for key <-
            ~w(couplings surfaces heaters absolute_tolerance_k max_substeps_per_interval battery_resource_id),
          key != "battery_resource_id" or Map.has_key?(params, "thermal_battery_resource_id"),
          into: %{} do
        unit =
          case key do
            "absolute_tolerance_k" -> "K"
            "max_substeps_per_interval" -> "1"
            _ -> nil
          end

        {key, Inputs.parameter(params, "thermal_" <> key, unit)}
      end

    row("network", "thermal_network", Map.put(config, "nodes", nodes), hd(entries).path)
  end

  defp thermal_row(params) do
    if Enum.any?(Map.keys(@thermal), &Map.has_key?(params, &1)),
      do: row("node", "thermal", parameters(params, @thermal), "$.parameters")
  end

  defp payloads(payloads, params) do
    Map.new(payloads, fn {model, [entry]} ->
      operating = parameters(params, model.design_parameters())
      {Registry.short(model), Map.merge(facts(entry), operating)}
    end)
  end

  defp finish(design, snapshot, entries, rows, payloads, targets) do
    params = design["parameters"]
    {hardware, state} = Inputs.materialize(%{"resources" => rows, "payloads" => payloads})
    used = state.parameters

    unused =
      for name <- Map.keys(params) -- Enum.uniq(used),
          not Enum.any?(state.errors, &(&1["path"] == "$.parameters.#{name}.unit")),
          do: Spec.issue("$.parameters.#{name}", "unused parameter or shadows a bound fact")

    issues = state.errors ++ unused

    with [] <- issues,
         {:ok, budget} <- Mass.build(design, snapshot, entries) do
      evidence = Compilation.build(design, snapshot, entries, hardware, state.origins, budget)

      fidelity =
        Fidelity.compiled(design, snapshot, entries, evidence, targets, state.binding_paths)

      names =
        Map.keys(params) ++
          Enum.flat_map(entries, &Map.keys(&1.values)) ++
          hardware_fields(hardware) ++ ["dry_mass_kg"]

      {:ok,
       %{
         electrical_loads: Orbital.Components.ElectricalLoad.compile(entries),
         hardware: hardware,
         evidence: evidence,
         fidelity: fidelity,
         mass_budget: budget,
         hardware_names: Enum.uniq(names)
       }}
    else
      {:error, _} = error -> error
      issues -> {:error, Enum.uniq(issues)}
    end
  end

  defp hardware_fields(map) when is_map(map),
    do: Map.keys(map) ++ Enum.flat_map(Map.values(map), &hardware_fields/1)

  defp hardware_fields(list) when is_list(list), do: Enum.flat_map(list, &hardware_fields/1)
  defp hardware_fields(_), do: []

  defp count(entries), do: Enum.sum_by(entries, & &1.instance["quantity"])

  defp parameters(params, units),
    do: Map.new(units, fn {name, unit} -> {name, Inputs.parameter(params, name, unit)} end)

  defp facts(entry), do: Map.new(entry.values, fn {key, _} -> {key, Inputs.fact(entry, key)} end)

  defp row(id, model, config, path),
    do: %{
      "id" => Inputs.derived(id, "reference_resource_id", [path]),
      "model" => Inputs.derived(model, "reference_model_name", [path]),
      "configuration" => config
    }

  defp battery(batteries, panels, conditioner, params) do
    inputs =
      Enum.flat_map(batteries, fn e ->
        [
          "$.instances[#{e.index}].quantity",
          e.path,
          ~s($snapshot.bindings["#{e.pin["id"]}"].parameters.capacity_wh)
        ]
      end)

    capacity = Enum.sum_by(batteries, &(&1.instance["quantity"] * &1.values["capacity_wh"]))

    capacity = Inputs.derived(capacity, "sum_installed_energy_wh", inputs)
    config = Map.put(Power.storage(batteries, conditioner, params), "capacity_wh", capacity)

    if panels == [],
      do: config,
      else: Map.put(config, "generation", generation(panels, conditioner, params))
  end

  defp generation(panels, conditioner, params) do
    list =
      for e <- panels, n <- 1..e.instance["quantity"] do
        %{
          "id" =>
            Inputs.derived("#{e.instance["id"]}-#{n}", "instance_unit_id", [
              "$.instances[#{e.index}].id",
              "$.instances[#{e.index}].quantity"
            ]),
          "normal_body" => mount(e, n, "normal_body"),
          "area_m2" => Inputs.fact(e, "area_m2", n),
          "efficiency" => Inputs.fact(e, "efficiency", n)
        }
        |> Map.merge(panel_rating(e, n, params))
        |> Map.merge(ArrayDrive.panel(e, n))
      end

    Power.array(conditioner, params)
    |> Map.put("kind", Inputs.derived("solar_array", "bound_generation_model", [hd(panels).path]))
    |> Map.put("panels", list)
  end

  defp panel_rating(
         %{binding: %{"model" => %{"variant" => "body_fixed_solar_array_v1"}}} = e,
         _,
         params
       ) do
    if Enum.any?(~w(array_wiring array_mismatch), &Map.has_key?(params, &1)),
      do:
        throw(
          {:invalid_design,
           Spec.issue(e.path, "installation losses require a rated panel measurement boundary")}
        )

    %{}
  end

  defp panel_rating(e, n, params) do
    basis = if e.binding["model"]["variant"] == "rated_cell_v2", do: "cell", else: "assembly"
    c = e.efficiency_fact["conditions"] || %{}

    temp =
      case c["temperature"] do
        %{"value" => t, "unit" => "K"} -> t
        %{"value" => t, "unit" => "Cel"} -> t + 273.15
        _ -> nil
      end

    flux =
      case c["irradiance"] do
        %{"value" => f, "unit" => "W/m2"} -> f
        _ -> nil
      end

    included =
      case get_in(c, ["included", "text"]) do
        "none" ->
          []

        value when is_binary(value) ->
          value |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.uniq() |> Enum.sort()

        _ ->
          [:missing]
      end

    unless is_number(temp) and is_number(flux) and get_in(c, ["spectrum", "text"]) == "AM0" and
             get_in(c, ["basis", "text"]) == basis and included -- ~w(mismatch wiring) == [] and
             (basis == "assembly" or included == []),
           do:
             throw(
               {:invalid_design,
                Spec.issue(e.path, "invalid efficiency measurement conditions or boundary")}
             )

    path =
      ~s($snapshot.records["#{elem(e.record_key, 0)}"]["#{elem(e.record_key, 1)}"].facts.#{e.binding["parameters"]["efficiency"]["fact"]}.conditions)

    rating =
      Map.new(
        %{
          "basis" => basis,
          "included" => included,
          "spectrum" => "AM0",
          "reference_temperature_k" => temp,
          "reference_irradiance_w_m2" => flux
        },
        fn {k, v} -> {k, Inputs.derived(v, "efficiency_measurement_conditions", [path])} end
      )

    numeric =
      for name <- Map.keys(e.values) -- ~w(area_m2 efficiency),
          into: rating,
          do: {name, Inputs.fact(e, name, n)}

    rating =
      Enum.reduce(~w(wiring mismatch), numeric, fn effect, acc ->
        name = "array_" <> effect

        if Map.has_key?(params, name) do
          if Map.has_key?(numeric, effect) or effect in included,
            do:
              throw(
                {:invalid_design,
                 Spec.issue(
                   "$.parameters.#{name}",
                   "already supplied by the panel binding or measurement boundary"
                 )}
              )

          Map.put(acc, effect, Inputs.parameter(params, name, "1"))
        else
          acc
        end
      end)

    %{"rating" => rating}
  end

  defp mount(e, n, key) do
    value = Enum.at(e.instance["mounting"], n - 1)[key]

    Inputs.derived(value, "installed_body_direction", [
      "$.instances[#{e.index}].mounting[#{n - 1}].#{key}"
    ])
  end

  defp wheels(entries, params) do
    config =
      parameters(params, %{
        "inertia_tensor_kg_m2" => "kg.m2",
        "max_unload_torque_body_nm" => "N.m"
      })

    units = for e <- entries, n <- 1..e.instance["quantity"], do: {e, n}

    Map.merge(config, %{
      "wheel_axes_body" => Enum.map(units, fn {e, n} -> mount(e, n, "axis_body") end),
      "momentum_capacity_nms" =>
        Enum.map(units, fn {e, n} -> Inputs.fact(e, "momentum_capacity_nms", n) end),
      "max_motor_torque_nm" =>
        Enum.map(units, fn {e, n} -> Inputs.fact(e, "max_motor_torque_nm", n) end)
    })
  end

  def instantiate(compiled, document, context \\ []) do
    with {:ok, result} <-
           Orbital.MissionReference.Design.Conditions.apply(compiled, document, context),
         {:ok, evidence} <- validate_models(result.hardware, result.evidence) do
      {:ok, %{result | evidence: evidence}}
    end
  end

  defp validate_models(hardware, evidence) do
    resources =
      for {row, index} <- Enum.with_index(hardware["resources"]) do
        module =
          %{
            "battery" => Battery,
            "data_storage" => DataStorage,
            "thermal" => Thermal,
            "thermal_network" => ThermalNetwork,
            "reaction_wheels" => ReactionWheels
          }[row["model"]]

        validate("$.resources[#{index}].configuration", fn ->
          case module.prepare(nil, nil, row["configuration"]) do
            {:ok, _, assumptions} ->
              {:ok, get_in(assumptions, ["generation_assumptions", "panel_ratings"])}

            {:error, reason} ->
              {:error, reason}
          end
        end)
      end

    payloads =
      for {name, payload} <- hardware["payloads"] do
        validate("$.payloads.#{name}", fn ->
          Registry.resolve!(Registry.models(), name).payload!(payload)
          {:ok, nil}
        end)
      end

    case for {:error, issue} <- resources ++ payloads, do: issue do
      [] ->
        case for {:ok, ratings} when is_list(ratings) <- resources, do: ratings do
          [ratings] -> {:ok, Map.put(evidence, "panel_ratings", ratings)}
          [] -> {:ok, evidence}
        end

      issues ->
        {:error, issues}
    end
  end

  defp validate(path, fun) do
    case fun.() do
      {:ok, _} = ok -> ok
      {:error, reason} -> {:error, Spec.issue(path, inspect(reason))}
    end
  rescue
    e in [ArgumentError, KeyError, FunctionClauseError, BadMapError, ArithmeticError] ->
      {:error, Spec.issue(path, Exception.message(e))}
  end
end
