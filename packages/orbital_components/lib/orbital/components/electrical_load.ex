defmodule Orbital.Components.ElectricalLoad do
  @moduledoc "Catalog state powers and sourced average equipment occupation by spacecraft mode."
  alias Orbital.Components.OperatingConditions
  alias Orbital.Artifact.Spec

  def id, do: "components.electrical_load"

  def fidelity_declaration do
    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "state_power_v1"},
      "component_kinds" => "any",
      "binding_parameters" => %{},
      "named_parameter_unit" => "W",
      "not_represented" => [],
      "out_of_scope" => [
        %{
          "id" => "other_properties",
          "description" => "Only equipment input power enters the mode balance.",
          "properties" => [],
          "properties_except" => ["equipment_input_power"],
          "conditions" => []
        }
      ]
    }
  end

  def compile(entries) do
    for e <- entries, e.binding["model"]["id"] == id(), into: %{} do
      if Enum.any?(e.values, fn {_, w} -> not is_number(w) or w < 0 end),
        do: throw({:invalid_design, Spec.issue(e.path, "state power must be nonnegative watts")})

      {e.instance["id"],
       %{
         quantity: e.instance["quantity"],
         states: e.values,
         pin: e.pin,
         facts: e.binding["parameters"],
         component: e.binding["component"]
       }}
    end
  end

  def derive(bound, input, instances) do
    cond do
      bound == %{} and input == nil ->
        {:ok, nil}

      bound == %{} ->
        {:error, [Spec.issue(input.path, "no bound electrical loads")]}

      input == nil ->
        {:error, [Spec.issue("$.loads.mode_equipment_states", "missing equipment activities")]}

      not is_map(input.value) or map_size(input.value) == 0 ->
        {:error, [Spec.issue(input.path, "expected activities by mode")]}

      true ->
        modes =
          Map.new(input.value, fn {mode, activities} ->
            path = input.path <> "." <> mode

            unless is_map(activities) and
                     MapSet.new(Map.keys(activities)) == MapSet.new(Map.keys(bound)),
                   do: invalid!(path, "activities must cover exactly the load-bound instances")

            terms =
              Enum.flat_map(Enum.sort(activities), fn {id, terms} ->
                instance_terms(id, Map.fetch!(bound, id), terms, path <> "." <> id)
              end)

            {mode,
             %{"power_load_w" => Enum.sum_by(terms, & &1["contribution_w"]), "terms" => terms}}
          end)

        {:ok,
         %{
           "modes" => modes,
           "unbound_instances" => Enum.sort(instances -- Map.keys(bound)),
           "origin" => OperatingConditions.origin(input)
         }}
    end
  catch
    {:invalid_load, issue} -> {:error, [issue]}
  end

  defp instance_terms(id, equipment, terms, path) when is_list(terms) do
    rows =
      terms
      |> Enum.with_index()
      |> Enum.map(fn {term, i} ->
        where = "#{path}[#{i}]"

        case term do
          %{"state" => state, "units" => units, "fraction" => fraction}
          when map_size(term) == 3 and is_integer(units) and units >= 1 and
                 units <= equipment.quantity and is_number(fraction) and fraction >= 0 and
                 fraction <= 1 ->
            w = Map.get(equipment.states, state) || invalid!(where, "unknown equipment state")

            %{
              "instance" => id,
              "binding" => equipment.pin,
              "component" => equipment.component,
              "state" => state,
              "fact" => equipment.facts[state],
              "unit_w" => w,
              "units" => units,
              "fraction" => fraction,
              "contribution_w" => units * fraction * w,
              "condition_path" => where
            }

          _ ->
            invalid!(where, "expected state, installed unit count and occupation fraction")
        end
      end)

    occupied = Enum.sum_by(rows, &(&1["units"] * &1["fraction"]))

    if abs(occupied - equipment.quantity) > 1.0e-9 * equipment.quantity,
      do: invalid!(path, "unit-time fractions must cover installed quantity")

    rows
  end

  defp instance_terms(_, _, _, path), do: invalid!(path, "expected equipment state terms")
  defp invalid!(path, message), do: throw({:invalid_load, Spec.issue(path, message)})
end
