defmodule Orbital.MissionReference.Design.Conditions do
  @moduledoc false
  alias Orbital.Components.OperatingConditions, as: Conditions
  alias Orbital.Artifact.Spec
  alias Orbital.MissionReference.Design.AllocatedPasses

  @units %{
    "initial_state" => %{
      "initial_wh" => "Wh",
      "network_state" => nil,
      "initial_temperature_k" => "K",
      "initial_momentum_nms" => "N.m.s",
      "initial_bit" => "bit"
    },
    "environment" => %{
      "generation" => nil,
      "network_environment" => nil,
      "solar_irradiance_w_m2" => "W/m2",
      "shadow_model" => nil,
      "irradiance" => nil,
      "solar_array_temperature_k" => "K",
      "life_losses" => nil,
      "array_age_years" => "a",
      "atmospheric_transmission" => "1",
      "solar_angular_diameter_deg" => "deg",
      "solar_radius_km" => "km",
      "solar_distance_km" => "km",
      "event_search" => nil,
      "disturbance_torque_body_nm" => "N.m",
      "sink_temperature_k" => "K"
    },
    "loads" => %{
      "phase_load_w" => "W",
      "mode_equipment_states" => nil,
      "phase_heat_w" => "W",
      "network_phase_heat_w" => "W",
      "phase_data_rate_bit_s" => "bit/s",
      "downlink_contacts" => nil,
      "allocated_passes" => nil
    },
    "policy" => %{
      "array_commands" => nil,
      "reserve_wh" => "Wh",
      "max_depth_of_discharge" => "1",
      "reserve_bit" => "bit",
      "allocation" => nil,
      "momentum_headroom_fraction" => "1",
      "torque_headroom_fraction" => "1",
      "unload_modes" => "N.m",
      "dry_mass_basis" => nil
    },
    "envelope" => %{"equipment_temperature_k" => "K"}
  }
  @categories Map.new(
                for {category, units} <- @units, name <- Map.keys(units), do: {name, category}
              )
  def names, do: Map.keys(@categories)

  def apply(compiled, document, context) do
    with {:ok, inputs} <- Conditions.inputs(document, @units, compiled.hardware_names),
         {:ok, load_report} <-
           Orbital.Components.ElectricalLoad.derive(
             compiled.electrical_loads,
             inputs["mode_equipment_states"],
             Enum.map(compiled.fidelity["entries"], & &1["instance"])
           ),
         {:ok, basis, dry_mass} <-
           Orbital.Components.Mass.select(compiled.mass_budget, inputs["dry_mass_basis"]),
         {:ok, findings} <-
           Conditions.temperature_findings(inputs["equipment_temperature_k"], compiled.fidelity) do
      {rows, origins} =
        compiled.hardware["resources"]
        |> Enum.with_index()
        |> Enum.map_reduce(%{}, fn {row, i}, origins ->
          path = "$.resources[#{i}].configuration"

          {config, fields} =
            row_inputs(
              row["model"],
              row["configuration"],
              inputs,
              Keyword.put(context, :configuration_path, path)
            )

          {Map.put(row, "configuration", config), Map.merge(origins, prefix(fields, path))}
        end)

      {payloads, origins} =
        Enum.reduce(compiled.hardware["payloads"], {%{}, origins}, fn {key, payload},
                                                                      {map, origins} ->
          {config, fields} =
            add(
              {payload, %{}},
              inputs,
              Orbital.MissionAnalysis.Models.Registry.resolve!(
                Orbital.MissionAnalysis.Models.Registry.models(),
                key
              ).operating_conditions()
            )

          {Map.put(map, key, config), Map.merge(origins, prefix(fields, "$.payloads.#{key}"))}
        end)

      origins =
        if input = inputs["dry_mass_basis"],
          do: Map.put(origins, "$.dry_mass_kg", Conditions.origin(input)),
          else: origins

      used = Enum.map(origins, fn {_, ref} -> ref["condition"]["name"] end)

      case Map.keys(inputs) --
             (Enum.uniq(used) ++ ["equipment_temperature_k", "mode_equipment_states"]) do
        [] ->
          {:ok,
           %{
             hardware: %{"resources" => rows, "payloads" => payloads},
             dry_mass_kg: dry_mass,
             evidence:
               Conditions.evidence(
                 document,
                 compiled.fidelity["compilation_sha256"],
                 origins,
                 findings
               )
               |> Map.put("dry_mass_basis", basis)
               |> then(fn evidence ->
                 if load_report, do: Map.put(evidence, "mode_loads", load_report), else: evidence
               end)
           }}

        unused ->
          {:error,
           Enum.map(unused, fn name ->
             Conditions.problem(
               "$.#{@categories[name]}.#{name}",
               "unknown_condition",
               "input is unused by the installed hardware"
             )
           end)}
      end
    end
  catch
    {:invalid, error} -> {:error, [error]}
  end

  defp row_inputs("battery", config, inputs, context) do
    {config, fields} = add({config, %{}}, inputs, ~w(initial_wh phase_load_w))

    {config, fields} =
      if dep = inputs["max_depth_of_discharge"] do
        if inputs["reserve_wh"],
          do:
            throw(
              {:invalid,
               Conditions.problem(
                 "$.policy.reserve_wh",
                 "conflicting_conditions",
                 "reserve_wh and max_depth_of_discharge both specify the battery reserve"
               )}
            )

        unless is_number(dep.value) and dep.value >= 0 and dep.value <= 1,
          do:
            throw(
              {:invalid, Spec.issue(dep.path, "expected depth fraction from zero through one")}
            )

        {Map.put(config, "reserve_wh", config["capacity_wh"] * (1 - dep.value)),
         Map.put(
           fields,
           "reserve_wh",
           Map.put(Conditions.origin(dep), "derived", %{
             "rule" => "capacity_times_retained_fraction",
             "hardware_path" => context[:configuration_path] <> ".capacity_wh"
           })
         )}
      else
        add({config, fields}, inputs, ["reserve_wh"])
      end

    if generation = config["generation"] do
      # A payload can independently require fixed irradiance while the array scales with distance.
      flux = if inputs["irradiance"], do: "irradiance", else: "solar_irradiance_w_m2"

      {generation, gen_fields} =
        add(
          {generation, %{}},
          inputs,
          ["shadow_model", flux],
          ~w(solar_array_temperature_k life_losses array_age_years solar_distance_km array_commands)
        )

      {generation, gen_fields} =
        if generation["shadow_model"] == "finite_sun",
          do:
            add(
              {generation, gen_fields},
              inputs,
              ~w(solar_radius_km event_search)
            ),
          else: {generation, gen_fields}

      {Map.put(config, "generation", generation),
       Map.merge(fields, prefix(gen_fields, "generation"))}
    else
      result = add({config, fields}, inputs, ["generation"])

      unless get_in(elem(result, 0), ["generation", "kind"]) in ~w(constant piecewise_constant),
        do:
          throw(
            {:invalid,
             Spec.issue("$.environment.generation.value", "expected declared bus power")}
          )

      result
    end
  end

  defp row_inputs("reaction_wheels", config, inputs, _),
    do:
      add(
        {config, %{}},
        inputs,
        ~w(initial_momentum_nms disturbance_torque_body_nm unload_modes),
        ~w(allocation momentum_headroom_fraction torque_headroom_fraction)
      )

  defp row_inputs("thermal_network", config, inputs, _) do
    {values, fields} =
      add({%{}, %{}}, inputs, ~w(network_state network_phase_heat_w), ~w(network_environment))

    state = values["network_state"]
    row = %{"id" => "network", "configuration" => config}
    packet = %{"network" => state}

    try do
      Orbital.MissionReference.Design.NetworkState.validate!([row], packet)

      row =
        Orbital.MissionReference.Design.NetworkState.reset(row, %{
          "thermal_network_state" => packet
        })

      result = Map.put(row["configuration"], "phase_heat_w", values["network_phase_heat_w"])

      result =
        if values["network_environment"],
          do: Map.put(result, "environment", values["network_environment"]),
          else: result

      {result, fields}
    rescue
      _ in [ArgumentError, KeyError] ->
        throw(
          {:invalid, Spec.issue("$.initial_state.network_state", "invalid thermal network state")}
        )
    end
  end

  defp row_inputs("thermal", config, inputs, _),
    do: add({config, %{}}, inputs, ~w(initial_temperature_k sink_temperature_k phase_heat_w))

  defp row_inputs("data_storage", config, inputs, context) do
    {config, fields} =
      add(
        {config, %{}},
        inputs,
        [],
        ~w(initial_bit phase_data_rate_bit_s reserve_bit downlink_contacts)
      )

    if passes = inputs["allocated_passes"] do
      try do
        values =
          config |> Map.take(["downlink_contacts"]) |> Map.put("allocated_passes", passes.value)

        contacts =
          AllocatedPasses.expand!(values, context[:asset], context[:time_scale])[
            "downlink_contacts"
          ]

        {Map.put(config, "downlink_contacts", contacts),
         Map.put(fields, "downlink_contacts", Conditions.origin(passes))}
      rescue
        e in [ArgumentError, KeyError] ->
          throw({:invalid, Spec.issue(passes.path, Exception.message(e))})
      end
    else
      {config, fields}
    end
  end

  defp add(start, inputs, required, optional \\ []) do
    Enum.reduce(required ++ Enum.filter(optional, &Map.has_key?(inputs, &1)), start, fn key,
                                                                                        {config,
                                                                                         fields} ->
      input =
        inputs[key] ||
          throw(
            {:invalid,
             Conditions.problem(
               "$.#{@categories[key]}.#{key}",
               "missing_condition",
               "required by installed hardware"
             )}
          )

      {Map.put(config, key, input.value), Conditions.trace(input, key, fields)}
    end)
  end

  defp prefix(fields, path), do: Map.new(fields, fn {k, v} -> {path <> "." <> k, v} end)
end
