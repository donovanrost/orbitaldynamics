defmodule Orbital.MissionAnalysis.Resource.Generation.SolarArray.Rating do
  @moduledoc "Normal-incidence photovoltaic rating at a study's temperature and age."
  alias Orbital.Foundation.Arguments
  alias Orbital.MissionAnalysis.Support

  @hardware ~w(packing mismatch wiring)
  @life ~w(radiation ultraviolet micrometeoroid thermal_cycling contamination)

  def derive(panel, conditions) do
    rating = Map.get(panel, "rating", %{})
    unless is_map(rating), do: raise(ArgumentError, "expected panel rating map")

    optional =
      ~w(basis included reference_temperature_k reference_irradiance_w_m2 spectrum gamma_pmp_per_k) ++
        @hardware

    Support.fields!(rating, Map.keys(Map.take(rating, optional)), "panel rating")
    basis = Map.get(rating, "basis", "assembly")
    included = Map.get(rating, "included", [])

    has_packing = Map.has_key?(rating, "packing")
    packing_matches_basis = {basis, has_packing} in [{"cell", true}, {"assembly", false}]

    unless packing_matches_basis and is_list(included) and
             included -- ~w(wiring mismatch) == [] and (basis == "assembly" or included == []),
           do: raise(ArgumentError, "invalid efficiency basis, measurement boundary or packing")

    if rating != %{} do
      unless Map.has_key?(rating, "basis") and
               (basis != "assembly" or Map.has_key?(rating, "included")),
             do:
               raise(
                 ArgumentError,
                 "declare the efficiency basis and assembly measurement boundary"
               )

      Arguments.positive!(rating["reference_temperature_k"], "rating temperature")
      Arguments.positive!(rating["reference_irradiance_w_m2"], "rating irradiance")
      unless rating["spectrum"] == "AM0", do: raise(ArgumentError, "expected AM0 rating")
    end

    hardware =
      for name <- @hardware, into: %{} do
        if name in included and Map.has_key?(rating, name),
          do: raise(ArgumentError, "#{name} already included in assembly efficiency")

        row =
          cond do
            name in included -> row(1, "included_in_efficiency")
            Map.has_key?(rating, name) -> row(factor!(rating[name]), "hardware_factor")
            true -> row(1, "not_applied")
          end

        {name,
         if(row["rule"] == "hardware_factor",
           do: Map.put(row, "input", "rating." <> name),
           else: row
         )}
      end

    life = Map.get(conditions, "life_losses", %{})
    unless is_map(life), do: raise(ArgumentError, "expected named life loss rules")
    Support.fields!(life, Map.keys(Map.take(life, @life)), "array life losses")
    age = conditions["array_age_years"]

    if age != nil do
      Arguments.number!(age, "array age", 0, 1.0e6)

      unless Enum.any?(life, fn {_, rule} ->
               is_map(rule) and Map.has_key?(rule, "annual_rate")
             end),
             do: raise(ArgumentError, "array age requires an annual rate")
    end

    effects =
      for name <- @life, into: hardware do
        row = life_factor(name, Map.fetch(life, name), age)

        {name,
         if(Map.has_key?(life, name),
           do: Map.put(row, "input", "life_losses." <> name),
           else: row
         )}
      end

    temperature = temperature(rating, conditions)
    factors = Map.put(effects, "temperature", temperature)

    k =
      if :null in [panel["area_m2"], panel["efficiency"]],
        do: :null,
        else:
          Enum.reduce(factors, panel["area_m2"] * panel["efficiency"], fn {_, effect}, acc ->
            acc * effect["factor"]
          end)

    {k,
     %{
       "id" => panel["id"],
       "effective_area_m2" => k,
       "factors" => factors,
       "basis" => basis,
       "rating" => rating
     }}
  end

  defp temperature(rating, conditions) do
    case {Map.fetch(rating, "gamma_pmp_per_k"),
          Map.fetch(conditions, "solar_array_temperature_k")} do
      {:error, :error} ->
        row(1, "not_applied")

      {{:ok, gamma}, {:ok, t}} ->
        Arguments.number!(gamma, "relative Pmp coefficient", -1, 1)
        Arguments.positive!(t, "array operating temperature")
        f = 1 + gamma * (t - rating["reference_temperature_k"])
        Arguments.positive!(f, "Pmp temperature factor")

        Map.merge(row(f, "linear_pmp"), %{
          "operating_temperature_k" => t,
          "input" => "solar_array_temperature_k"
        })

      _ ->
        raise ArgumentError, "Pmp coefficient and operating temperature must be supplied together"
    end
  end

  defp life_factor(_, :error, _), do: row(1, "not_applied")

  defp life_factor("radiation", {:ok, %{"factor" => f, "fluence_1mev_e_cm2" => dose} = rule}, _)
       when map_size(rule) == 2 do
    Arguments.number!(dose, "electron-equivalent fluence", 0, 1.0e30)
    Map.merge(rule, row(factor!(f), "fluence_remaining_factor"))
  end

  defp life_factor(n, {:ok, %{"factor" => f} = rule}, _)
       when n != "radiation" and map_size(rule) == 1,
       do: row(factor!(f), "remaining_factor")

  defp life_factor(n, {:ok, %{"annual_rate" => r} = rule}, age)
       when n != "radiation" and map_size(rule) == 1 and is_number(age) and is_number(r) and
              r >= 0 and r < 1,
       do:
         Map.merge(rule, row(:math.pow(1 - r, age), "annual_compounding"))
         |> Map.put("age_years", age)

  defp life_factor(n, _, _), do: raise(ArgumentError, "invalid #{n} loss rule or missing age")
  defp factor!(f) when is_number(f) and f > 0 and f <= 1, do: f
  defp factor!(_), do: raise(ArgumentError, "remaining factor must be in (0,1]")
  defp row(f, rule), do: %{"factor" => f, "rule" => rule}
end
