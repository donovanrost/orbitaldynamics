defmodule Orbital.Propulsion do
  @moduledoc "Compile pinned tank and thruster ratings into named, constant vacuum operating points."
  alias Orbital.Artifact.{Encoding, Spec}
  alias Orbital.Components.{Design, FidelityDeclaration}
  alias Orbital.Foundation.{Spacecraft, Vector3}
  alias Orbital.Propulsion.Fidelity
  @g0 9.80665
  def g0, do: @g0
  defdelegate fidelity_declarations(), to: Fidelity, as: :declarations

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
    with {:ok, entries} <- Design.resolve(design, snapshot) do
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
      dry = mass(params, "dry_mass_kg")
      loaded = mass(params, "loaded_kg")
      max_load = tank.values["max_load_kg"]

      require_value(
        dry > 0 and loaded <= max_load,
        "$.parameters",
        "expected positive dry mass and load within tank rating"
      )

      reserves = reserves(get_in(params, ["reserves", "value"]) || [], max_load)
      held = Enum.sum_by(reserves, & &1["mass_kg"])
      floor = dry + held
      usable = loaded - held
      require_value(usable >= 0, "$.parameters.reserves", "reserves exceed loaded mass")
      ullage = ullage(tank.values, loaded)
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
        "catalog_sha256" => catalog,
        "design_sha256" => Encoding.content_digest(design),
        "parameters" => params,
        "origins" => origins
      }

      digest = Encoding.content_digest(evidence)
      modes = get_in(params, ["modes", "value"])

      require_value(
        is_map(modes) and map_size(modes) > 0,
        "$.parameters.modes",
        "expected named operating modes"
      )

      points = Map.new(modes, fn {name, mode} -> {name, point(name, mode, units, digest)} end)

      system = %{
        id: design["id"],
        digest: digest,
        catalog_sha256: catalog,
        design_sha256: evidence["design_sha256"],
        modes: points,
        reserves: reserves,
        dry_mass_kg: dry,
        loaded_kg: loaded,
        max_load_kg: max_load,
        floor_kg: floor,
        usable_kg: usable,
        ullage_m3: ullage
      }

      {:ok, %{system: system, evidence: evidence}}
    end
  catch
    {:issues, issues} -> {:error, issues}
  end

  def compile(_, _), do: {:error, [Spec.issue("$.catalog", "expected a catalog snapshot")]}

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

  defp mass(params, key) do
    case params[key] do
      %{"unit" => "kg", "value" => v} when is_number(v) and v >= 0 -> v
      _ -> fail("$.parameters." <> key, "expected a nonnegative mass in kg")
    end
  end

  defp reserves(rows, max_load) when is_list(rows) do
    Enum.map(rows, fn row ->
      case row do
        %{"name" => name, "basis" => basis, "value" => v, "source" => source}
        when is_binary(name) and name != "" and is_binary(source) and source != "" and
               is_number(v) and v >= 0 and basis in ["kg", "fraction_of_max_load"] ->
          Map.put(row, "mass_kg", if(basis == "kg", do: v, else: v * max_load))

        _ ->
          fail("$.parameters.reserves", "invalid sourced reserve")
      end
    end)
  end

  defp reserves(_, _), do: fail("$.parameters.reserves", "expected list")

  defp ullage(%{"volume_m3" => volume, "density_kg_m3" => density}, load) do
    free = volume - load / density
    require_value(free >= 0, "$.parameters.loaded_kg", "load exceeds tank volume")
    free
  end

  defp ullage(_, _), do: nil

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
        is_list(axis) and abs(Vector3.norm(List.to_tuple(axis)) - 1) <= 1.0e-10,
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

  defp point(name, %{"members" => members} = mode, units, digest)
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

    net =
      Enum.reduce(active, {0, 0, 0}, fn u, acc ->
        Vector3.add(acc, Vector3.scale(List.to_tuple(u["axis"]), u["thrust_n"]))
      end)

    force = Vector3.norm(net)

    require_value(
      force > 1.0e-12 * Enum.sum_by(active, & &1["thrust_n"]),
      path,
      "cancelled thrust resultant"
    )

    mdot = Enum.sum_by(active, &(&1["thrust_n"] / (@g0 * &1["isp_s"])))
    efficiency = Map.get(mode, "efficiency", 1)

    require_value(
      is_number(efficiency) and efficiency > 0 and efficiency <= 1,
      path,
      "invalid thrust efficiency"
    )

    %{
      mode: name,
      system_digest: digest,
      thrust_n: force * efficiency,
      isp_s: force * efficiency / (mdot * @g0),
      mass_flow_kg_s: mdot,
      axis_body: Tuple.to_list(Vector3.scale(net, 1 / force)),
      units: active
    }
  end

  defp point(name, _, _, _),
    do: fail("$.parameters.modes." <> name, "expected a nonempty member list")

  defp require_value(true, _, _), do: :ok
  defp require_value(false, path, message), do: fail(path, message)
  defp fail(path, message), do: throw({:issues, [Spec.issue(path, message)]})
end
