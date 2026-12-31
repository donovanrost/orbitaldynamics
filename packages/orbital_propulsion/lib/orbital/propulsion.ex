defmodule Orbital.Propulsion do
  @moduledoc "Compile pinned tank and thruster ratings into named, constant vacuum operating points."
  alias Orbital.Artifact.{Encoding, Spec}
  alias Orbital.Components.{Design, FidelityDeclaration, Mass, OperatingConditions}
  alias Orbital.Foundation.{Spacecraft, Vector3}
  alias Orbital.Propulsion.{Fidelity, Native}
  @g0 9.80665
  def g0, do: @g0
  defdelegate fidelity_declarations(), to: Fidelity, as: :declarations

  @conditions %{
    "initial_state" => %{"loaded_kg" => "kg"},
    "policy" => %{"reserves" => nil, "dry_mass_basis" => nil},
    "envelope" => %{"equipment_temperature_k" => "K"}
  }

  def compile(
        design,
        %{
          dataset: %Orbital.Artifact.Dataset{kind: "component.catalog", sha256: catalog},
          records: records,
          bindings: bindings,
          binding_origins: _,
          record_origins: _
        } = snapshot
      )
      when is_map(records) and is_map(bindings) do
    with {:ok, entries} <- Design.resolve(design, snapshot),
         {:ok, budget} <- Mass.build(design, snapshot, entries) do
      selected =
        Enum.filter(entries, &String.starts_with?(&1.binding["model"]["id"], "propulsion."))

      declarations = Map.new(Fidelity.declarations(), &{&1["model"], &1})

      for e <- selected do
        model = e.binding["model"]

        case FidelityDeclaration.selection_issues(
               declarations[model],
               e.binding,
               records[e.record_key]["kind"],
               e.path
             ) do
          [] -> :ok
          issues -> throw({:issues, issues})
        end

        for {key, value} <- e.values do
          selection = e.binding["parameters"][key]
          fact = records[e.record_key]["facts"][selection["fact"]]

          require_value(
            fact["property"] == declarations[model]["binding_parameters"][key]["property"],
            e.path,
            "incompatible fact property for #{key}"
          )

          require_value(
            value > 0 and (key != "max_duty_fraction" or value <= 1),
            e.path,
            "invalid rating #{key}"
          )
        end
      end

      {tanks, thrusters} =
        Enum.split_with(selected, &(&1.binding["model"]["id"] == "propulsion.tank"))

      require_value(length(tanks) == 1, "$.instances", "expected a single tank binding")
      tank = hd(tanks)
      require_value(tank.instance["quantity"] == 1, tank.path, "expected one tank")
      params = design["parameters"]

      for key <- Map.keys(params) -- ["modes"] do
        kind =
          if Enum.any?(@conditions, fn {_, names} -> Map.has_key?(names, key) end),
            do: "condition_in_design",
            else: "unknown_parameter"

        throw(
          {:issues,
           [
             OperatingConditions.problem(
               "$.parameters.#{key}",
               kind,
               "unexpected propulsion design input"
             )
           ]}
        )
      end

      units = Map.new(thrusters, fn e -> {{e.instance["id"], e.binding["id"]}, units(e)} end)

      origins =
        for e <- selected do
          %{
            "instance" => e.instance,
            "pin" => e.pin,
            "record" => e.binding["component"],
            "binding_origin" => snapshot.binding_origins[e.binding_key],
            "record_origin" => snapshot.record_origins[e.record_key],
            "parameters" =>
              Map.new(e.binding["parameters"], fn {key, selection} ->
                fact = records[e.record_key]["facts"][selection["fact"]]

                {key,
                 Map.merge(selection, Map.take(fact, ~w(source conditions)))
                 |> Map.put("value", e.values[key])}
              end)
          }
        end

      evidence = %{
        "mass_budget_sha256" => Encoding.content_digest(budget),
        "catalog_sha256" => catalog,
        "design_sha256" => Encoding.content_digest(design),
        "parameters" => params,
        "origins" => origins
      }

      modes = get_in(params, ["modes", "value"])

      require_value(
        is_map(modes) and map_size(modes) > 0,
        "$.parameters.modes",
        "expected named operating modes"
      )

      points = points(modes, units)

      hardware = %{id: design["id"], tank: tank.values, modes: points}
      evidence = Map.put(evidence, "hardware_sha256", Encoding.content_digest(hardware))
      digest = Encoding.content_digest(evidence)
      targets = Map.put(declarations, Mass.model(), Mass.fidelity_declaration())
      fidelity_entries = Enum.filter(entries, &Map.has_key?(targets, &1.binding["model"]))

      fidelity =
        Orbital.Components.Fidelity.compiled(
          design,
          snapshot,
          fidelity_entries,
          evidence,
          targets,
          %{}
        )

      hardware_names = ["dry_mass_kg", "modes" | Enum.flat_map(entries, &Map.keys(&1.values))]

      {:ok,
       %{
         hardware: hardware,
         evidence: evidence,
         digest: digest,
         mass_budget: budget,
         hardware_names: hardware_names,
         fidelity: fidelity
       }}
    end
  catch
    {:issues, issues} -> {:error, issues}
  end

  def compile(_, _), do: {:error, [Spec.issue("$.catalog", "expected a catalog snapshot")]}

  def instantiate(compiled, document) do
    with {:ok, inputs} <-
           OperatingConditions.inputs(document, @conditions, compiled.hardware_names),
         {:ok, basis, dry} <- Mass.select(compiled.mass_budget, inputs["dry_mass_basis"]),
         {:ok, findings} <-
           OperatingConditions.temperature_findings(
             inputs["equipment_temperature_k"],
             compiled.fidelity
           ) do
      load =
        inputs["loaded_kg"] ||
          throw(
            {:issues,
             [
               OperatingConditions.problem(
                 "$.initial_state.loaded_kg",
                 "missing_condition",
                 "required propellant load"
               )
             ]}
          )

      loaded = load.value
      tank = compiled.hardware.tank
      max_load = tank["max_load_kg"]

      require_value(
        is_number(loaded) and loaded >= 0 and loaded <= max_load,
        load.path,
        "expected load within tank rating"
      )

      require_value(dry > 0, "$.mass", "expected positive dry mass")

      reserves =
        reserve_rows(if(inputs["reserves"], do: inputs["reserves"].value, else: []))

      {reserves, floor, usable, free} = allocate(reserves, tank, dry, loaded)

      origins =
        Enum.reduce(inputs, %{}, fn {key, input}, acc ->
          OperatingConditions.trace(input, "$." <> key, acc)
        end)

      evidence =
        OperatingConditions.evidence(document, compiled.digest, origins, findings)
        |> Map.put("dry_mass_basis", basis)

      digest = Encoding.content_digest(evidence)

      modes =
        Map.new(compiled.hardware.modes, fn {name, mode} ->
          {name, Map.put(mode, :system_digest, digest)}
        end)

      system = %{
        id: compiled.hardware.id,
        digest: digest,
        modes: modes,
        reserves: reserves,
        dry_mass_kg: dry,
        dry_mass_basis: basis,
        mass_budget_sha256: compiled.evidence["mass_budget_sha256"],
        design_sha256: compiled.evidence["design_sha256"],
        catalog_sha256: compiled.evidence["catalog_sha256"],
        loaded_kg: loaded,
        max_load_kg: max_load,
        floor_kg: floor,
        usable_kg: usable,
        ullage_m3: free
      }

      {:ok, %{system: system, evidence: evidence}}
    end
  catch
    {:issues, issues} -> {:error, issues}
  end

  def operating_point(system, name), do: Map.fetch(system.modes, name)

  @doc "Check a serialized fixed operating point against its defining flow and axis equations."
  def consistent_point?(thrust, isp, flow, [x, y, z])
      when is_number(thrust) and thrust > 0 and is_number(isp) and isp > 0 and is_number(flow) and
             flow > 0 and is_number(x) and is_number(y) and is_number(z) do
    abs(thrust - isp * @g0 * flow) <= 1.0e-10 * thrust and
      abs(Vector3.norm({x, y, z}) - 1) <= 1.0e-10
  end

  def consistent_point?(_, _, _, _), do: false

  def spacecraft(system, opts \\ []) do
    Spacecraft.new!(
      Keyword.get(opts, :id, system.id),
      system.floor_kg,
      Keyword.put(opts, :propellant_mass_kg, system.usable_kg)
    )
  end

  defp reserve_rows(rows) when is_list(rows) do
    Enum.map(rows, fn row ->
      case row do
        %{"name" => name, "basis" => basis, "value" => v, "source" => source}
        when is_binary(name) and name != "" and is_binary(source) and source != "" and
               is_number(v) and v >= 0 and basis in ["kg", "fraction_of_max_load"] ->
          row

        _ ->
          fail("$.policy.reserves.value", "invalid sourced reserve")
      end
    end)
  end

  defp reserve_rows(_), do: fail("$.policy.reserves.value", "expected list")

  defp allocate(rows, tank, dry, loaded) do
    case Native.load_tank(tank, dry, loaded, rows) do
      {:ok, {masses, floor, usable, free}} ->
        reserves = Enum.zip_with(rows, masses, &Map.put(&1, "mass_kg", &2))
        {reserves, floor, usable, free}

      {:error, :insufficient} ->
        fail("$.policy.reserves.value", "reserves exceed loaded mass")

      {:error, :volume} ->
        fail("$.initial_state.loaded_kg.value", "load exceeds tank volume")

      {:error, :rating} ->
        fail("$.initial_state.loaded_kg.value", "expected load within tank rating")

      {:error, :dry_mass} ->
        fail("$.mass", "expected positive dry mass")

      {:error, :dry_overflow} ->
        fail("$.mass", "value outside binary64 range")

      {:error, :arithmetic} ->
        fail("$.initial_state.loaded_kg.value", "value outside binary64 range")
    end
  end

  defp valid_axis?([x, y, z], path) when is_number(x) and is_number(y) and is_number(z) do
    abs(Vector3.norm({x, y, z}) - 1) <= 1.0e-10
  rescue
    ArithmeticError -> fail(path, "value outside binary64 range")
  end

  defp valid_axis?(_, _), do: false

  defp units(e) do
    mounts = e.instance["mounting"]

    require_value(
      is_list(mounts) and length(mounts) == e.instance["quantity"],
      e.path,
      "one mounting direction required per unit"
    )

    for {mount, index} <- Enum.with_index(mounts) do
      axis = mount["axis_body"]

      require_value(
        valid_axis?(axis, e.path),
        e.path,
        "expected unit mounting direction"
      )

      Map.merge(e.values, %{
        "id" => e.instance["id"] <> "/" <> to_string(index),
        "axis" => axis,
        "pin" => e.pin
      })
    end
  end

  # A numeric failure in a selected mode precedes any later selection issue.
  defp points(modes, units) do
    {prefix, failure} =
      Enum.reduce_while(modes, {[], nil}, fn {name, mode}, {acc, nil} ->
        try do
          {:cont, {[select(name, mode, units) | acc], nil}}
        catch
          {:issues, _} = failure -> {:halt, {acc, failure}}
        end
      end)

    points = combine(Enum.reverse(prefix))
    if failure, do: throw(failure)
    points
  end

  defp select(name, %{"members" => members} = mode, units)
       when is_list(members) and members != [] do
    path = "$.parameters.modes." <> name

    active =
      Enum.flat_map(members, fn member ->
        case member do
          %{"instance" => i, "binding" => b} ->
            available = units[{i, b}] || fail(path, "unknown thruster selection")
            indices = Map.get(member, "indices", Enum.to_list(0..(length(available) - 1)))
            require_value(is_list(indices) and indices != [], path, "expected unit indices")

            Enum.map(indices, fn n ->
              require_value(
                is_integer(n) and n >= 0 and n < length(available),
                path,
                "invalid unit index"
              )

              Enum.at(available, n)
            end)

          _ ->
            fail(path, "expected instance and binding")
        end
      end)

    require_value(
      length(Enum.uniq_by(active, & &1["id"])) == length(active),
      path,
      "duplicate physical unit"
    )

    {name, active, Map.get(mode, "efficiency", 1)}
  end

  defp select(name, _, _),
    do: fail("$.parameters.modes." <> name, "expected a nonempty member list")

  defp combine(rows) do
    case Native.combine(rows) do
      {:ok, points} ->
        Enum.zip_with(rows, points, fn {name, active, _}, {force, isp, flow, axis} ->
          {name,
           %{
             mode: name,
             thrust_n: force,
             isp_s: isp,
             mass_flow_kg_s: flow,
             axis_body: Tuple.to_list(axis),
             units: active
           }}
        end)
        |> Map.new()

      {:error, {index, reason}} ->
        {name, _, _} = Enum.at(rows, index)
        path = "$.parameters.modes." <> name

        case reason do
          :cancelled ->
            fail(path, "cancelled thrust resultant")

          :efficiency ->
            fail(path, "invalid thrust efficiency")

          error when error in [:invalid, :arithmetic] ->
            fail(path, "value outside binary64 range")
        end
    end
  end

  defp require_value(true, _, _), do: :ok
  defp require_value(false, path, message), do: fail(path, message)
  defp fail(path, message), do: throw({:issues, [Spec.issue(path, message)]})
end
