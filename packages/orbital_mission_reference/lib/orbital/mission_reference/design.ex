defmodule Orbital.MissionReference.Design do
  @moduledoc "Compile a versioned spacecraft design into reference planner resource rows and payloads."
  alias Orbital.Artifact.{Dataset, Spec}
  alias Orbital.Components.{Compilation, Design, Fidelity, FidelityDeclaration}
  alias Orbital.MissionAnalysis.Resource.{Battery, DataStorage, ReactionWheels, Thermal}
  alias Orbital.MissionReference.Design.{Inputs, Power}
  alias Orbital.Reflector.Models.Illumination

  @battery "mission_analysis.resource.battery"
  @panel "mission_analysis.resource_generation.solar_array"
  @wheel "mission_analysis.resource.reaction_wheels"
  @mirror "mission_analysis.model.illumination"
  @doc "Component fidelity declarations for the variants supported by this compiler."
  def fidelity_declarations do
    Enum.map(
      [
        Battery,
        DataStorage,
        Orbital.MissionAnalysis.Resource.Generation.SolarArray,
        ReactionWheels,
        Illumination
      ],
      & &1.fidelity_declaration()
    ) ++ [Battery.rated_fidelity_declaration(), Power.fidelity_declaration()]
  end

  defp targets, do: Map.new(fidelity_declarations(), &{&1["model"], &1})

  @thermal %{
    "initial_temperature_k" => "K",
    "heat_capacity_j_k" => "J/K",
    "sink_temperature_k" => "K",
    "conductance_w_k" => "W/K",
    "minimum_temperature_k" => "K",
    "maximum_temperature_k" => "K",
    "phase_heat_w" => "W"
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
    with {:ok, _} <- Dataset.from_map(Dataset.to_map(dataset)),
         {:ok, entries} <- Design.resolve(design, snapshot),
         targets = targets(),
         [] <- selection_issues(entries, snapshot, targets) do
      assemble(design, snapshot, entries, targets)
    else
      {:error, :invalid_dataset} -> {:error, [Spec.issue("$.catalog", "invalid catalog dataset")]}
      {:error, _} = error -> error
      issues -> {:error, issues}
    end
  end

  def compile(_, _),
    do: {:error, [Spec.issue("$.catalog", "expected a verified catalog snapshot")]}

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
          if keys == [],
            do: not Map.has_key?(instance, "mounting"),
            else:
              is_list(mounting) and length(mounting) == instance["quantity"] and
                Enum.all?(mounting, fn m ->
                  Enum.sort(Map.keys(m)) == Enum.sort(keys) and
                    Enum.all?(Map.values(m), &unit_vector?/1)
                end)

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
    panels = Map.get(grouped, @panel, [])
    wheels = Map.get(grouped, @wheel, [])
    mirrors = Map.get(grouped, @mirror, [])
    recorders = Map.get(grouped, DataStorage.id(), [])
    conditioners = Map.get(grouped, Power.id(), [])
    params = design["parameters"]

    checks = [
      {length(Enum.uniq_by(batteries, & &1.pin)) <= 1, "battery packs must share one binding"},
      {panels == [] or batteries != [], "solar generation requires a battery"},
      {count(conditioners) <= 1, "at most one power conditioner supported"},
      {conditioners == [] or panels != [],
       "power conditioner requires installed panels and battery"},
      {count(recorders) <= 1, "at most one recorder supported"},
      {count(panels) <= 32, "at most 32 panels supported"},
      {count(wheels) in [0, 3], "exactly three wheels required"},
      {count(mirrors) <= 1, "at most one illumination payload supported"}
    ]

    issues = for {false, reason} <- checks, do: Spec.issue("$.instances", reason)

    if issues == [] do
      rows =
        [
          battery_row(batteries, panels, List.first(conditioners), params),
          wheel_row(wheels, params),
          thermal_row(params),
          recorder_row(recorders, params)
        ]
        |> Enum.reject(&is_nil/1)

      finish(design, snapshot, entries, rows, payloads(mirrors, params), targets)
    else
      {:error, issues}
    end
  end

  defp battery_row([], _, _, _), do: nil

  defp battery_row([first | _] = entries, panels, conditioner, params),
    do: row("battery", "battery", battery(entries, panels, conditioner, params), first.path)

  defp recorder_row([], _), do: nil

  defp recorder_row([entry], params) do
    optional =
      Map.take(%{"reserve_bit" => "bit", "phase_data_rate_bit_s" => "bit/s"}, Map.keys(params))

    config = facts(entry)
    {capacity, config} = Map.pop!(config, "usable_capacity_bit")

    row(
      "recorder",
      "data_storage",
      config |> Map.put("capacity_bit", capacity) |> Map.merge(parameters(params, optional)),
      entry.path
    )
  end

  defp wheel_row([], _), do: nil

  defp wheel_row([first | _] = entries, params),
    do: row("wheels", "reaction_wheels", wheels(entries, params), first.path)

  defp thermal_row(params) do
    if Enum.any?(Map.keys(@thermal), &Map.has_key?(params, &1)),
      do: row("node", "thermal", parameters(params, @thermal), "$.parameters")
  end

  defp payloads([], _), do: %{}

  defp payloads([mirror], params) do
    operating =
      parameters(params, %{
        "atmospheric_transmission" => "1",
        "solar_irradiance_w_m2" => "W/m2",
        "solar_angular_diameter_deg" => "deg",
        "max_mirror_incidence_deg" => "deg",
        "max_tracking_rate_deg_s" => "deg/s"
      })

    %{"illumination" => Map.merge(facts(mirror), operating)}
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
    issues = if issues == [], do: model_issues(hardware), else: issues

    if issues == [] do
      evidence = Compilation.build(design, snapshot, entries, hardware, state.origins)

      fidelity =
        Fidelity.compiled(design, snapshot, entries, evidence, targets, state.binding_paths)

      {:ok, %{hardware: hardware, evidence: evidence, fidelity: fidelity}}
    else
      {:error, Enum.uniq(issues)}
    end
  end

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
    config = parameters(params, %{"initial_wh" => "Wh", "phase_load_w" => "W"})

    Map.merge(config, Power.storage(batteries, conditioner, params))
    |> Map.put("reserve_wh", Power.reserve(params, capacity))
    |> Map.put("capacity_wh", capacity)
    |> Map.put("generation", generation(panels, conditioner, params))
  end

  defp generation([], _, params) do
    case params["generation"] do
      %{"value" => %{"kind" => kind}} when kind in ["constant", "piecewise_constant"] ->
        Inputs.parameter(params, "generation", nil)

      nil ->
        Inputs.parameter(params, "generation", nil)

      _ ->
        {:error,
         Spec.issue(
           "$.parameters.generation",
           "expected declared constant or piecewise_constant bus power"
         )}
    end
  end

  defp generation(panels, conditioner, params) do
    config =
      parameters(params, %{
        "solar_irradiance_w_m2" => "W/m2",
        "shadow_model" => nil
      })

    finite =
      if get_in(params, ["shadow_model", "value"]) == "finite_sun",
        do:
          parameters(params, %{
            "solar_radius_km" => "km",
            "solar_distance_km" => "km",
            "event_search" => nil
          }),
        else: %{}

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
      end

    Map.merge(config, Power.array(conditioner, params))
    |> Map.merge(finite)
    |> Map.put("kind", Inputs.derived("solar_array", "bound_generation_model", [hd(panels).path]))
    |> Map.put("panels", list)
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
        "principal_moments_kg_m2" => "kg.m2",
        "initial_momentum_nms" => "N.m.s",
        "disturbance_torque_body_nm" => "N.m",
        "max_unload_torque_body_nm" => "N.m",
        "unload_modes" => "N.m"
      })

    headroom = Map.take(params, ~w(momentum_headroom_fraction torque_headroom_fraction))

    config =
      Map.merge(
        config,
        Map.new(headroom, fn {key, _} -> {key, Inputs.parameter(params, key, "1")} end)
      )

    units = for e <- entries, n <- 1..e.instance["quantity"], do: {e, n}

    Map.merge(config, %{
      "frame" =>
        Inputs.derived("body_principal_axes", "mounting_frame_is_principal_body_frame", [
          hd(entries).path
        ]),
      "wheel_axes_body" => Enum.map(units, fn {e, n} -> mount(e, n, "axis_body") end),
      "momentum_capacity_nms" =>
        Enum.map(units, fn {e, n} -> Inputs.fact(e, "momentum_capacity_nms", n) end),
      "max_motor_torque_nm" =>
        Enum.map(units, fn {e, n} -> Inputs.fact(e, "max_motor_torque_nm", n) end)
    })
  end

  defp model_issues(hardware) do
    resources =
      for {row, index} <- Enum.with_index(hardware["resources"]) do
        module =
          %{
            "battery" => Battery,
            "data_storage" => DataStorage,
            "thermal" => Thermal,
            "reaction_wheels" => ReactionWheels
          }[
            row["model"]
          ]

        validate("$.resources[#{index}].configuration", fn ->
          module.prepare(nil, nil, row["configuration"])
        end)
      end

    payloads =
      for {"illumination", payload} <- hardware["payloads"],
          do: validate("$.payloads.illumination", fn -> Illumination.payload!(payload) end)

    List.flatten(resources ++ payloads)
  end

  defp validate(path, fun) do
    fun.()
    []
  rescue
    e in [ArgumentError, KeyError, FunctionClauseError, ArithmeticError] ->
      [Spec.issue(path, Exception.message(e))]
  end
end
