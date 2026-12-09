defmodule Orbital.MissionReference.Design.Power do
  @moduledoc "Compile constant electrical path efficiencies and continuous terminal ratings to bus-side constraints."
  alias Orbital.Artifact.Spec
  alias Orbital.MissionReference.Design.Inputs

  def id, do: "mission_reference.power_conditioning"

  def fidelity_declaration do
    slots =
      for {name, unit, description} <- [
            {"array_conversion_efficiency", "1",
             "Array terminal to load bus conversion efficiency."},
            {"charge_regulator_efficiency", "1",
             "Load bus to pack terminal conversion efficiency."},
            {"discharge_regulator_efficiency", "1",
             "Pack terminal to load bus conversion efficiency."},
            {"max_array_input_w", "W", "Maximum total input power accepted across all panels."}
          ],
          into: %{} do
        {name,
         %{
           "unit" => unit,
           "property" => name,
           "required" => unit == "1",
           "description" => description
         }}
      end

    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "constant_conversion_v1"},
      "component_kinds" => ["power_conditioner"],
      "binding_parameters" => slots,
      "not_represented" => [
        %{
          "id" => "operating_point",
          "description" =>
            "Constant conversion at the specified operating point. No I–V tracking, operating-point capture, per-channel limits or load-dependent efficiency.",
          "properties" => ~w(iv_curve capture_fraction channel_limit load_efficiency),
          "conditions" => ["operating_point"]
        }
      ],
      "out_of_scope" => []
    }
  end

  def array(nil, params),
    do: %{"bus_efficiency" => Inputs.parameter(params, "bus_efficiency", "1")}

  def array(unit, _) do
    limits =
      if Map.has_key?(unit.values, "max_array_input_w"),
        do: %{"max_array_input_w" => Inputs.fact(unit, "max_array_input_w")},
        else: %{}

    Map.put(limits, "bus_efficiency", Inputs.fact(unit, "array_conversion_efficiency"))
  end

  def reserve(params, capacity) do
    if Map.has_key?(params, "max_depth_of_discharge") do
      depth =
        checked(
          Inputs.parameter(params, "max_depth_of_discharge", "1"),
          "$.parameters.max_depth_of_discharge",
          0,
          1
        )

      Inputs.calculate("capacity_times_retained_fraction", [capacity, depth], fn wh, dod ->
        wh * (1 - dod)
      end)
    else
      Inputs.parameter(params, "reserve_wh", "Wh")
    end
  end

  def storage([first | _] = packs, conditioner, params) do
    rated = first.binding["model"]["variant"] == "rate_limited_energy_balance_v2"

    for direction <- ~w(charge discharge), reduce: %{} do
      config ->
        lumped = direction <> "_efficiency"

        if is_nil(conditioner) and not rated do
          source =
            if Map.has_key?(first.values, lumped),
              do: Inputs.fact(first, lumped),
              else: Inputs.binding_parameter(packs, params, lumped, "1")

          Map.put(config, lumped, source)
        else
          cell_name = "cell_" <> lumped

          cell =
            if rated and not Map.has_key?(first.values, cell_name) do
              checked(
                Inputs.binding_parameter(packs, params, cell_name, "1"),
                "$.parameters.#{cell_name}",
                1.0e-12,
                1
              )
            else
              factor(first, params, cell_name)
            end

          regulator = factor(conditioner, params, direction <> "_regulator_efficiency")

          efficiency =
            if Map.has_key?(first.values, lumped) do
              {:error,
               Spec.issue(
                 first.path,
                 "legacy lumped efficiency conflicts with separate regulator and cell efficiencies"
               )}
            else
              Inputs.calculate("regulator_times_cell_efficiency", [regulator, cell], &Kernel.*/2)
            end

          Map.put(config, lumped, efficiency)
          |> add_rating(packs, direction, regulator)
        end
    end
  end

  defp factor(unit, params, name) do
    {input, path} =
      if unit && Map.has_key?(unit.values, name),
        do: {Inputs.selected(unit, name), unit.path},
        else: {Inputs.parameter(params, name, "1"), "$.parameters.#{name}"}

    checked(input, path, 1.0e-12, 1)
  end

  defp checked(input, path, low, high) when elem(input, 0) in [:value, :binding_parameter] do
    value = elem(input, 1)

    if value == :null or (is_number(value) and value >= low and value <= high),
      do: input,
      else: {:error, Spec.issue(path, "expected a value in [#{low}, #{high}]")}
  end

  defp checked(error, _, _, _), do: error

  defp add_rating(config, [first | _] = packs, direction, regulator) do
    slot = "max_#{direction}_terminal_w"

    if Map.has_key?(first.values, slot) do
      quantity =
        Inputs.derived(
          Enum.sum_by(packs, & &1.instance["quantity"]),
          "installed_quantity",
          Enum.map(packs, &"$.instances[#{&1.index}].quantity")
        )

      power = checked(Inputs.selected(first, slot), first.path, 0, 1.0e12)

      rule =
        if direction == "charge",
          do: "terminal_rating_divided_by_regulator_efficiency",
          else: "terminal_rating_times_regulator_efficiency"

      rating =
        Inputs.calculate(rule, [quantity, power, regulator], fn n, w, eta ->
          if direction == "charge", do: n * w / eta, else: n * w * eta
        end)

      Map.put(config, "max_#{direction}_bus_w", rating)
    else
      config
    end
  end
end
