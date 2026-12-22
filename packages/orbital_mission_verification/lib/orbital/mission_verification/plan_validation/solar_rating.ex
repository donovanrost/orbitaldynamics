defmodule Orbital.MissionVerification.PlanValidation.SolarRating do
  @moduledoc "Rebuild panel conversion at the declared operating temperature and service age."
  @unused %{"factor" => 1, "rule" => "not_applied"}
  @losses ~w(contamination micrometeoroid radiation thermal_cycling ultraviolet)

  def derive(g) do
    for p <- g["panels"] do
      r = Map.get(p, "rating", %{})
      basis = Map.get(r, "basis", "assembly")
      included = Map.get(r, "included", [])

      unless (basis == "cell" and Map.has_key?(r, "packing") and included == []) or
               (basis == "assembly" and not Map.has_key?(r, "packing") and
                  included -- ~w(wiring mismatch) == []),
             do: raise(ArgumentError, "invalid panel efficiency boundary")

      hardware =
        Map.new(~w(packing wiring mismatch), fn key ->
          effect =
            case {key in included, Map.fetch(r, key)} do
              {true, :error} ->
                %{"factor" => 1, "rule" => "included_in_efficiency"}

              {false, :error} ->
                @unused

              {false, {:ok, v}} ->
                %{
                  "factor" => fraction!(v),
                  "rule" => "hardware_factor",
                  "input" => "rating." <> key
                }

              _ ->
                raise ArgumentError, "panel loss counted twice"
            end

          {key, effect}
        end)

      losses = Map.get(g, "life_losses", %{})
      unless Map.keys(losses) -- @losses == [], do: raise(ArgumentError, "unknown panel loss")

      effects =
        Enum.reduce(@losses, hardware, fn k, acc ->
          effect =
            case Map.fetch(losses, k) do
              :error ->
                @unused

              {:ok, rule} ->
                Map.put(loss(k, rule, g["array_age_years"]), "input", "life_losses." <> k)
            end

          Map.put(acc, k, effect)
        end)

      factors = Map.put(effects, "temperature", temperature(r, g))
      efficiency = Enum.reduce(factors, p["efficiency"], fn {_, v}, eta -> eta * v["factor"] end)

      %{
        "id" => p["id"],
        "rating" => r,
        "basis" => basis,
        "factors" => factors,
        "effective_area_m2" => efficiency * p["area_m2"]
      }
    end
  end

  defp temperature(r, g) do
    case {r["gamma_pmp_per_k"], g["solar_array_temperature_k"]} do
      {nil, nil} ->
        @unused

      {gamma, t} when is_number(gamma) and abs(gamma) <= 1 and is_number(t) and t > 0 ->
        factor = 1 + gamma * (t - r["reference_temperature_k"])
        unless factor > 0, do: raise(ArgumentError, "invalid solar temperature factor")

        %{
          "rule" => "linear_pmp",
          "input" => "solar_array_temperature_k",
          "operating_temperature_k" => t,
          "factor" => factor
        }

      _ ->
        raise ArgumentError, "incomplete panel temperature inputs"
    end
  end

  defp loss("radiation", %{"factor" => v, "fluence_1mev_e_cm2" => dose} = rule, _)
       when map_size(rule) == 2 and is_number(dose) and dose >= 0 and dose <= 1.0e30,
       do: %{
         "factor" => fraction!(v),
         "fluence_1mev_e_cm2" => dose,
         "rule" => "fluence_remaining_factor"
       }

  defp loss(k, %{"factor" => v} = rule, _) when k != "radiation" and map_size(rule) == 1,
    do: %{"factor" => fraction!(v), "rule" => "remaining_factor"}

  defp loss(k, %{"annual_rate" => v} = rule, age)
       when k != "radiation" and map_size(rule) == 1 and is_number(v) and v >= 0 and v < 1 and
              is_number(age) and age >= 0 and age <= 1.0e6,
       do: %{
         "annual_rate" => v,
         "age_years" => age,
         "rule" => "annual_compounding",
         "factor" => :math.pow(1 - v, age)
       }

  defp loss(_, _, _), do: raise(ArgumentError, "invalid solar loss")
  defp fraction!(v) when is_number(v) and v > 0 and v <= 1, do: v
  defp fraction!(_), do: raise(ArgumentError, "invalid remaining power fraction")
end
