defmodule OrbitalDynamics.CampaignPlanner.MissionStateResourceSources do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.Resources.ResourceSummary

  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  alias OrbitalDynamics.CampaignEvidence.Feedback.Normalization

  def summaries(mission_state) do
    resources =
      mission_state
      |> Map.get("resources", %{})
      |> Encoding.stringify_keys()

    resources
    |> summary_sources(mission_state)
    |> ResourceSummary.to_maps()
  end

  def summary_inputs(mission_state) do
    case Map.get(mission_state, "resource_summaries") do
      summaries when is_list(summaries) and summaries != [] ->
        summaries

      _other ->
        summaries(mission_state)
    end
    |> Enum.map(&Encoding.stringify_keys(&1))
  end

  def source_path(mission_state, field) do
    if explicit_summaries?(mission_state) do
      "mission_state.resource_summaries.#{field}"
    else
      "mission_state.resources.#{field}"
    end
  end

  def explicit_summaries?(mission_state) do
    case Map.get(mission_state, "resource_summaries") do
      summaries when is_list(summaries) and summaries != [] -> true
      _other -> false
    end
  end

  def unavailable_sources(mission_state, field) do
    mission_state
    |> summary_inputs()
    |> Enum.map(&normalize_availability_source(&1, mission_state))
    |> Enum.filter(&(&1[field] == false and &1["spacecraft_id"] not in [nil, ""]))
    |> Enum.sort_by(& &1["spacecraft_id"])
  end

  def lowest_margin_source(mission_state, field) do
    source =
      mission_state
      |> margin_sources(field)
      |> List.first()

    source || raw_margin_source(mission_state, field)
  end

  def margin_sources(mission_state, field) do
    mission_state
    |> metric_sources()
    |> Enum.filter(&(is_number(&1[field]) and &1["spacecraft_id"] not in [nil, ""]))
    |> Enum.sort_by(&{&1[field], &1["spacecraft_id"]})
    |> case do
      [] ->
        case raw_margin_source(mission_state, field) do
          nil -> []
          source -> [source]
        end

      sources ->
        sources
    end
  end

  def metric_sources(mission_state) do
    mission_state
    |> summary_inputs()
    |> Enum.map(&normalize_metric_source(&1, mission_state))
  end

  def spacecraft_id(mission_state) do
    mission_state
    |> Map.get("spacecraft_states", [])
    |> Enum.map(&Encoding.stringify_keys(&1))
    |> Enum.find_value(fn state ->
      Map.get(state, "scenario_id") || Map.get(state, "spacecraft_id") || Map.get(state, "id")
    end) || "mission_state_resources"
  end

  defp normalize_availability_source(summary, mission_state) do
    summary
    |> normalize_metric_source(mission_state)
    |> Normalization.normalize_resource_availability_aliases()
  end

  defp normalize_metric_source(summary, mission_state) do
    summary =
      summary
      |> Encoding.stringify_keys()
      |> Map.put_new(
        "spacecraft_id",
        Map.get(Encoding.stringify_keys(summary), "scenario_id") ||
          spacecraft_id(mission_state)
      )

    summary
    |> List.wrap()
    |> ResourceSummary.to_maps()
    |> List.first()
  rescue
    ArgumentError ->
      summary
  end

  defp raw_margin_source(mission_state, field) do
    if explicit_summaries?(mission_state) do
      nil
    else
      resources =
        mission_state
        |> Map.get("resources", %{})
        |> Encoding.stringify_keys()

      value =
        Map.get(resources, field) ||
          if(field == "downlink_margin", do: Map.get(resources, "downlink_capacity_margin"))

      case ScalarValues.numeric_or_nil(value) do
        margin when is_number(margin) ->
          %{
            "spacecraft_id" => spacecraft_id(mission_state),
            field => margin,
            "source_quality" => "operator_supplied",
            "provenance" => %{"source" => "mission_state.resources"}
          }

        _value ->
          nil
      end
    end
  end

  defp summary_sources(resources, mission_state) when is_list(resources) do
    resources
    |> Enum.map(&summary_source(&1, mission_state, "mission_state.resources"))
    |> Enum.reject(&is_nil/1)
  end

  defp summary_sources(resources, mission_state) when is_map(resources) do
    nested_sources =
      resources
      |> nested_sources()
      |> Enum.map(&summary_source(&1, mission_state, "mission_state.resources"))
      |> Enum.reject(&is_nil/1)

    case {nested_sources, summary_source?(resources)} do
      {[], true} ->
        [
          summary_source(
            resources,
            mission_state,
            "mission_state.resources"
          )
        ]
        |> Enum.reject(&is_nil/1)

      {sources, _single_source?} ->
        sources
    end
  end

  defp summary_sources(_resources, _mission_state), do: []

  def nested_sources(resources) do
    [
      Map.get(resources, "spacecraft"),
      Map.get(resources, "spacecraft_resources")
    ]
    |> Enum.flat_map(fn
      values when is_list(values) -> values
      %{} = value -> [value]
      _other -> []
    end)
  end

  defp summary_source(source, mission_state, provenance_source) do
    source =
      source
      |> Encoding.stringify_keys()
      |> Normalization.normalize_resource_margin_aliases()
      |> Normalization.normalize_resource_availability_aliases()

    if summary_source?(source) do
      source
      |> Map.take(source_fields())
      |> Map.put_new(
        "spacecraft_id",
        Map.get(source, "scenario_id") ||
          Map.get(source, "id") ||
          spacecraft_id(mission_state)
      )
      |> Map.delete("scenario_id")
      |> Map.put("source_quality", "operator_supplied")
      |> Map.put("assumptions", %{"model" => "mission_state_resources_summary"})
      |> Map.put("provenance", %{"source" => provenance_source})
    end
  end

  defp source_fields do
    [
      "spacecraft_id",
      "scenario_id",
      "mode",
      "fuel_margin",
      "power_margin",
      "battery_capacity_wh",
      "battery_energy_used_wh",
      "battery_state_of_charge",
      "storage_capacity_mb",
      "storage_used_mb",
      "storage_margin",
      "downlink_capacity_mb",
      "downlink_margin",
      "thermal_margin_c",
      "spacecraft_available",
      "payload_available",
      "antenna_available",
      "degraded"
    ]
  end

  defp summary_source?(resources) when is_map(resources) do
    resources
    |> Normalization.normalize_resource_margin_aliases()
    |> Normalization.normalize_resource_availability_aliases()
    |> Map.take(value_fields())
    |> map_size()
    |> Kernel.>(0)
  end

  defp summary_source?(_resources), do: false

  defp value_fields do
    source_fields() -- ["spacecraft_id", "scenario_id"]
  end
end
