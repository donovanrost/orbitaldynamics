defmodule Orbital.Components.Mass.Allowance do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{Fields, Source}
  field :name, Fields.stem(), required: true
  field :basis, enum(~w(kg fraction_of_basic_equipment)), required: true
  field :value, :number, min: 0, required: true
  field :category, Fields.stem(), required: true
  field :source, Source.type(), required: true
end

defmodule Orbital.Components.Mass.Policy do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{Fields, Mass, Source}

  field :growth_policy, :object, required: true, closed: true do
    field :fractions, map_of(number(min: 0), key_pattern: Fields.stem_pattern()), required: true
    field :source, Source.type(), required: true
  end

  field :system_margin, :object, required: true, closed: true do
    field :fraction, :number, min: 0, required: true
    field :source, Source.type(), required: true
  end

  field :allowances, list_of(nested(Mass.Allowance)), required: true

  def semantic_checks(policy, path) do
    allowances = policy["allowances"]

    if length(allowances) == length(Enum.uniq_by(allowances, & &1["name"])),
      do: [],
      else: [issue(path <> ".allowances", "duplicate allowance name")]
  end
end

defmodule Orbital.Components.Mass.Equipment do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  alias Orbital.Components.{Binding, Design, Fields, Source}
  field :instance, Fields.stem(), required: true
  field :quantity, integer(min: 1), required: true
  field :unit_mass_kg, :number, min: 0, required: true

  field :component, :object, required: true, closed: true do
    field :id, Fields.record_id(), required: true
    field :record_revision, Fields.text(), required: true
    field :sha256, Fields.sha(), required: true
  end

  field :binding, nested(Design.Pin), required: true
  field :selection, nested(Binding.Parameter), required: true
  field :source, Source.type(), required: true
  field :category, Fields.stem(), required: true
  field :basic_kg, :number, min: 0, required: true
  field :growth_fraction, :number, min: 0, required: true
  field :growth_kg, :number, min: 0, required: true
end

defmodule Orbital.Components.Mass.AllowanceRow do
  @moduledoc false
  use Orbital.Artifact.Spec, fragment: true, closed: true
  field :allowance, nested(Orbital.Components.Mass.Allowance), required: true
  field :category, Orbital.Components.Fields.stem(), required: true
  field :basic_kg, :number, min: 0, required: true
  field :growth_fraction, :number, min: 0, required: true
  field :growth_kg, :number, min: 0, required: true
end

defmodule Orbital.Components.Mass do
  @moduledoc "Equipment growth is applied to basic mass, then system margin to predicted dry mass."
  use Orbital.Artifact.Spec,
    contract: "spacecraft_mass_budget.v1",
    family: "spacecraft_mass_budget",
    version: 1,
    closed: true,
    json_boundary: true

  alias Orbital.Components.{FidelityDeclaration, Mass}

  schema_contract_field()
  field :equipment, list_of(nested(Mass.Equipment)), required: true
  field :allowances, list_of(nested(Mass.AllowanceRow)), required: true
  field :policy, nested(Mass.Policy), required: true

  field :system_margin_convention, :string,
    const: "fraction_of_predicted_dry_mass",
    required: true

  field :totals, :object, closed: true, required: true do
    for key <- ~w(basic growth predicted system_margin with_system_margin)a do
      field key, :number, min: 0, required: true
    end
  end

  @model %{"id" => "components.mass_properties", "variant" => "point_mass_v1"}
  def model, do: @model

  def fidelity_declaration do
    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => @model,
      "component_kinds" => "any",
      "binding_parameters" => %{
        "unit_mass_kg" => %{
          "property" => "mass",
          "unit" => "kg",
          "required" => true,
          "description" => "Dry mass of one installed unit."
        }
      },
      "not_represented" => [
        %{
          "id" => "mass_distribution",
          "description" =>
            "No centre of mass, inertia, or dispersion beyond the selected mass statistic.",
          "properties" => ~w(inertia centre_of_mass),
          "conditions" => []
        }
      ],
      "out_of_scope" => [
        %{
          "id" => "non_mass_properties",
          "description" => "Only the selected dry mass contributes to the roll-up.",
          "properties" => [],
          "properties_except" => ~w(mass inertia centre_of_mass),
          "conditions" => []
        }
      ]
    }
  end

  @doc "Select the dry mass carried into a study from its explicit sizing convention."
  def select(budget, input) do
    basis = if input, do: input.value, else: "with_system_margin"

    if basis in ~w(basic predicted with_system_margin) do
      {:ok, basis, budget["totals"][basis]}
    else
      {:error, [issue(input.path, "expected basic, predicted or with_system_margin")]}
    end
  end

  @doc "Roll up a validated design and its resolved pins, counting each installation once."
  def build(design, snapshot, entries) do
    pins =
      entries
      |> Enum.filter(&(&1.binding["model"]["id"] == @model["id"]))
      |> Enum.group_by(& &1.index)

    policy = design["mass"]
    fractions = policy["growth_policy"]["fractions"]

    with {:ok, equipment} <- equipment(design, pins, fractions, snapshot),
         {:ok, allowances} <-
           allowances(policy["allowances"], fractions, sum(equipment, "basic_kg")) do
      {:ok,
       %{
         "schema_contract" => "spacecraft_mass_budget.v1",
         "equipment" => equipment,
         "allowances" => allowances,
         "policy" => policy,
         "system_margin_convention" => "fraction_of_predicted_dry_mass",
         "totals" => totals(equipment ++ allowances, policy)
       }}
    end
  end

  defp totals(rows, policy) do
    basic = sum(rows, "basic_kg")
    growth = sum(rows, "growth_kg")
    predicted = basic + growth
    margin = predicted * policy["system_margin"]["fraction"]

    %{
      "basic" => basic,
      "growth" => growth,
      "predicted" => predicted,
      "system_margin" => margin,
      "with_system_margin" => predicted + margin
    }
  end

  def semantic_checks(budget, path) do
    rows = budget["equipment"] ++ budget["allowances"]
    policy = budget["policy"]

    row_issues =
      for row <- rows,
          row["growth_fraction"] != policy["growth_policy"]["fractions"][row["category"]] or
            row["growth_kg"] != row["basic_kg"] * row["growth_fraction"],
          do: issue(path, "growth row disagrees with maturity policy")

    equipment = budget["equipment"]
    base = sum(equipment, "basic_kg")

    equipment_issues =
      for row <- equipment,
          row["basic_kg"] != row["quantity"] * row["unit_mass_kg"] or row["unit_mass_kg"] <= 0 or
            row["selection"]["unit"] != "kg",
          do: issue(path <> ".equipment", "invalid equipment mass derivation")

    allowance_issues =
      for row <- budget["allowances"],
          a = row["allowance"],
          row["basic_kg"] != if(a["basis"] == "kg", do: a["value"], else: a["value"] * base) or
            a["category"] != row["category"],
          do: issue(path <> ".allowances", "invalid allowance derivation")

    totals_issues =
      if budget["totals"] == totals(rows, policy),
        do: [],
        else: [issue(path <> ".totals", "totals disagree with mass rows")]

    policy_issues =
      if Enum.map(budget["allowances"], & &1["allowance"]) == policy["allowances"],
        do: [],
        else: [issue(path <> ".allowances", "allowances differ from policy")]

    Enum.uniq(
      row_issues ++ equipment_issues ++ allowance_issues ++ totals_issues ++ policy_issues
    )
  end

  defp equipment(design, pins, fractions, snapshot) do
    design["instances"]
    |> Enum.with_index()
    |> Enum.map(fn {instance, i} ->
      path = "$.instances[#{i}]"

      case pins[i] do
        [%{binding: %{"model" => @model}} = entry] ->
          equipment_row(entry, instance, path, fractions, snapshot)

        [entry] ->
          {:error, [issue(entry.path, "unsupported mass model variant")]}

        _ ->
          {:error, [issue(path <> ".bindings", "expected exactly one per-unit mass binding")]}
      end
    end)
    |> collect()
  end

  defp equipment_row(e, instance, path, fractions, snapshot) do
    record = snapshot.records[e.record_key]
    selection = e.binding["parameters"]["unit_mass_kg"]
    fact = record["facts"][selection["fact"]]
    mass = e.values["unit_mass_kg"]
    category = instance["maturity"]

    with [] <-
           FidelityDeclaration.selection_issues(
             fidelity_declaration(),
             e.binding,
             record["kind"],
             e.path
           ),
         true <- fact["property"] == "mass" and mass > 0,
         {:ok, growth} <-
           growth_row(instance["quantity"] * mass, category, fractions, path <> ".maturity") do
      {:ok,
       Map.merge(growth, %{
         "instance" => instance["id"],
         "quantity" => instance["quantity"],
         "unit_mass_kg" => mass,
         "component" => e.binding["component"],
         "binding" => e.pin,
         "selection" => selection,
         "source" => fact["source"]
       })}
    else
      false -> {:error, [issue(e.path, "expected a positive per-unit mass fact in kg")]}
      issues when is_list(issues) -> {:error, issues}
      error -> error
    end
  end

  defp allowances(items, fractions, equipment_mass) do
    items
    |> Enum.with_index()
    |> Enum.map(fn {item, i} ->
      basic = if item["basis"] == "kg", do: item["value"], else: equipment_mass * item["value"]

      with {:ok, row} <-
             growth_row(basic, item["category"], fractions, "$.mass.allowances[#{i}].category") do
        {:ok, Map.put(row, "allowance", item)}
      end
    end)
    |> collect()
  end

  defp growth_row(basic, category, fractions, path) do
    case Map.fetch(fractions, category) do
      {:ok, fraction} ->
        {:ok,
         %{
           "category" => category,
           "basic_kg" => basic,
           "growth_fraction" => fraction,
           "growth_kg" => fraction * basic
         }}

      :error ->
        {:error, [issue(path, "missing maturity category in growth policy")]}
    end
  end

  defp collect(results) do
    case for {:error, errors} <- results, error <- errors, do: error do
      [] -> {:ok, for({:ok, row} <- results, do: row)}
      errors -> {:error, errors}
    end
  end

  defp sum(rows, field), do: Enum.sum_by(rows, &Map.fetch!(&1, field))
end
