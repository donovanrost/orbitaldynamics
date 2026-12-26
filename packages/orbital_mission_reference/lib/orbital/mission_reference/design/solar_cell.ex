defmodule Orbital.MissionReference.Design.SolarCell do
  @moduledoc """
  Assemble a solar generation configuration from an attributed AM0 cell,
  installed panels and channels, and illumination and degradation conditions.
  Radiation data is selected at an exact recorded fluence, without extrapolation.
  """
  alias Orbital.Components.Record
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray
  alias SolarArray.Electrical

  def configuration!(record, design, study) do
    unless Record.issues(record) == [] and record["kind"] == "solar_cell",
      do: raise(ArgumentError, "invalid solar cell record")

    geometry =
      if Map.has_key?(design, "structure"), do: ~w(structure group_illumination), else: []

    Orbital.Foundation.Arguments.fields!(
      design,
      ~w(panels channels) ++ geometry,
      "electrical installation"
    )

    f = record["facts"]

    conditions = %{
      "temperature" => %{"value" => f["reference_k"]["value"], "unit" => "K"},
      "irradiance" => %{"value" => f["reference_w_m2"]["value"], "unit" => "W/m2"},
      "spectrum" => %{"text" => "AM0"},
      "fluence" => %{"value" => 0, "unit" => "1/cm2"}
    }

    cell =
      for {k, unit} <- Electrical.units(), into: %{} do
        %{
          "type" => "quantity",
          "property" => ^k,
          "value" => value,
          "unit" => ^unit,
          "conditions" => ^conditions
        } = f[k]

        {k, value}
      end

    {fluence, study} = Map.pop(study, "fluence_1mev_e_cm2", 0)

    radiation =
      for key <- ~w(il_remaining voc_remaining), into: %{"fluence_1mev_e_cm2" => fluence} do
        %{
          "type" => "curve",
          "property" => ^key,
          "conditions" => ^conditions,
          "x" => %{"quantity" => "fluence_1mev_e_cm2", "unit" => "1/cm2"},
          "y" => %{"quantity" => ^key, "unit" => "1"},
          "points" => points
        } = f[key]

        [_, factor] = Enum.find(points, fn [x, _] -> x == fluence end)
        {key, factor}
      end

    {optical, study} = Map.pop(study, "transmission", 1)

    if Enum.any?(
         ~w(kind panels electrical structure group_illumination),
         &Map.has_key?(study, &1)
       ),
       do: raise(ArgumentError, "duplicate array inputs")

    config =
      Map.merge(Map.merge(study, Map.take(design, geometry)), %{
        "kind" => "solar_array",
        "panels" => design["panels"],
        "electrical" => %{
          "cell" => cell,
          "channels" => design["channels"],
          "radiation" => radiation,
          "transmission" => optical
        }
      })

    {:ok, _, _} = SolarArray.prepare(nil, nil, config)
    config
  rescue
    MatchError -> raise ArgumentError, "inconsistent solar facts, units, conditions or fluence"
  end

  def fidelity_declaration do
    params =
      for {key, unit} <- Electrical.units(), into: %{} do
        {key,
         %{
           "property" => key,
           "unit" => unit,
           "required" => true,
           "description" => String.replace(key, "_", " ") <> " per cell"
         }}
      end

    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => SolarArray.id(), "variant" => "electrical_solar_array_v1"},
      "validation_record" => SolarArray.id() <> ".electrical_solar_array_v1",
      "component_kinds" => ["solar_cell"],
      "binding_parameters" => params,
      "not_represented" => [
        %{
          "id" => "junctions",
          "description" =>
            "One lumped diode per illumination group. Optional structural shadows reduce tiled cells to one fraction per bypass group. Spectral mismatch and reverse breakdown are excluded.",
          "conditions" => [],
          "properties" => ["spectral_response", "breakdown_voltage"]
        }
      ],
      "out_of_scope" => []
    }
  end
end
