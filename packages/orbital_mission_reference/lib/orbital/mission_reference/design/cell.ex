defmodule Orbital.MissionReference.Design.Cell do
  @moduledoc """
  Assemble an attributed cell record into a battery configuration.
  The installation supplies series and parallel counts and, for a regulated bus, converter efficiencies.
  The study supplies initial SOC, depth policy, temperature, loads and generation.
  """
  alias Orbital.Components.Record
  alias Orbital.MissionAnalysis.Resource.Battery.Circuit

  @units %{
    "capacity_ah" => "A.h",
    "min_v" => "V",
    "max_v" => "V",
    "charge_a" => "A",
    "discharge_a" => "A",
    "charge_min_k" => "K",
    "charge_max_k" => "K",
    "discharge_min_k" => "K",
    "discharge_max_k" => "K",
    "capacitance_f" => "F",
    "calendar_days" => "d",
    "throughput_ah" => "A.h"
  }

  def configuration!(record, design, study) do
    unless Record.issues(record) == [] and record["kind"] == "battery",
      do: raise(ArgumentError, "invalid cell record")

    Orbital.Foundation.Arguments.fields!(
      design,
      if(Circuit.direct?(study),
        do: ~w(series parallel),
        else: ~w(series parallel charge_converter_efficiency discharge_converter_efficiency)
      ),
      "pack"
    )

    f = record["facts"]
    {z, u} = curve(f["ocv_v"], "ocv_v", "V")
    {^z, e} = curve(f["entropy_v_k"], "entropy_v_k", "V/K")
    ref = temperature(f["ocv_v"])
    ^ref = temperature(f["entropy_v_k"])

    [charge, discharge] =
      for key <- ~w(charge_ohm discharge_ohm) do
        rows(f, key, fn fact ->
          {^z, values} = curve(fact, key, "Ohm")
          values
        end)
      end

    {t, ch} = charge
    {^t, dis} = discharge
    {^t, rp} = rows(f, "resistance_ohm", &quantity(&1, "resistance_ohm", "Ohm"))
    values = Map.new(@units, fn {k, unit} -> {k, quantity(f[k], k, unit)} end)

    ageing =
      for key <- ~w(capacity resistance), into: %{} do
        laws =
          for kind <- ~w(calendar cycle), into: %{} do
            coeff =
              for name <- ~w(coefficient activation_k exponent stress_exponent), into: %{} do
                k = Enum.join([key, kind, name], "_")
                ^ref = temperature(f[k])
                {name, quantity(f[k], k, if(name == "activation_k", do: "K", else: "1"))}
              end

            {kind, coeff}
          end

        {key, laws}
      end

    cell =
      Map.take(values, ~w(capacity_ah min_v max_v charge_a discharge_a))
      |> Map.merge(%{
        "soc" => z,
        "ocv_v" => u,
        "entropy_v_k" => e,
        "reference_k" => ref,
        "temperature_k" => t,
        "charge_ohm" => ch,
        "discharge_ohm" => dis,
        "charge_window_k" => [values["charge_min_k"], values["charge_max_k"]],
        "discharge_window_k" => [values["discharge_min_k"], values["discharge_max_k"]],
        "rc" => %{"capacitance_f" => values["capacitance_f"], "resistance_ohm" => rp},
        "ageing" =>
          Map.merge(ageing, %{
            "reference_k" => ref,
            "calendar_days" => values["calendar_days"],
            "throughput_ah" => values["throughput_ah"]
          })
      })

    config =
      study
      |> Map.merge(design)
      |> Map.merge(%{"storage" => "equivalent_circuit", "cell" => cell})

    Circuit.prepare(config)
    config
  rescue
    _ in [MatchError, FunctionClauseError, KeyError] ->
      raise ArgumentError, "inconsistent cell properties, units or grids"
  end

  defp temperature(%{"conditions" => %{"temperature" => %{"unit" => "K", "value" => k}}}), do: k
  defp quantity(%{"property" => k, "type" => "quantity", "unit" => u, "value" => x}, k, u), do: x

  defp curve(
         %{
           "property" => k,
           "x" => %{"quantity" => "soc", "unit" => "1"},
           "y" => %{"quantity" => k, "unit" => unit},
           "points" => points
         },
         k,
         unit
       ),
       do: Enum.unzip(Enum.map(points, &List.to_tuple/1))

  defp rows(f, key, read) do
    for({_, %{"property" => ^key} = fact} <- f, do: {temperature(fact), read.(fact)})
    |> Enum.sort()
    |> Enum.unzip()
  end

  def fidelity_declaration do
    units =
      Map.merge(@units, %{
        "ocv_v" => "V",
        "entropy_v_k" => "V/K",
        "charge_ohm" => "Ohm",
        "discharge_ohm" => "Ohm",
        "resistance_ohm" => "Ohm"
      })

    units =
      for output <- ~w(capacity resistance),
          mode <- ~w(calendar cycle),
          key <- ~w(coefficient activation_k exponent stress_exponent),
          reduce: units do
        acc ->
          Map.put(
            acc,
            Enum.join([output, mode, key], "_"),
            if(key == "activation_k", do: "K", else: "1")
          )
      end

    params =
      for {key, unit} <- units,
          into: %{},
          do:
            {key,
             %{
               "unit" => unit,
               "property" => key,
               "required" => true,
               "description" => String.replace(key, "_", " ") <> " per cell"
             }}

    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{
        "id" => "mission_analysis.resource.battery",
        "variant" => "equivalent_circuit_v1"
      },
      "validation_record" =>
        Orbital.MissionAnalysis.Resource.Battery.id() <> ".equivalent_circuit_v1",
      "component_kinds" => ["battery"],
      "binding_parameters" => params,
      "not_represented" => [
        %{
          "id" => "imbalance",
          "description" => "All cells share one state.",
          "conditions" => [],
          "properties" => ["imbalance"]
        }
      ],
      "out_of_scope" => []
    }
  end
end
