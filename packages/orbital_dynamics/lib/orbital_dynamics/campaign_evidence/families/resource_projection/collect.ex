defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.Collect do
  @moduledoc """
  Resource projection reports (`resource_projection_report.v1`) and the resource projection flow
  summaries that are preserved as reports.
  """

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @pressure_fields ~w(resource_pressure_status resource_pressure_types
                      resource_pressure_ground_station_ids_by_type
                      resource_pressure_source_window_ids_by_type
                      resource_pressure_station_calendar_entry_ids_by_type
                      resource_pressure_station_calendar_provider_ids_by_type
                      resource_pressure_station_calendar_provider_entry_ids_by_type)

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    report_keys = Collect.keys(["resource_projection_report"])
    flow_keys = Collect.keys(["resource_projection_flow_summary"])

    %{
      refresh: %{
        direct: report_keys ++ flow_keys,
        artifact_fields: [:artifact | report_keys ++ flow_keys],
        build_order: :direct_first,
        rules: [
          {:report,
           [
             {:all,
              [
                {:list, ["projected_resources"]},
                {:contract, [nil, "resource_projection_report.v1"]}
              ]}
           ]},
          {:fun, &from_flow_summary/1}
        ],
        review: %{
          type: "resource_projection_review",
          action: "review_resource_projection",
          rows_key: "source_resource_projection",
          embedded: ["source_resource_projection"],
          defaults:
            [{"spacecraft_id", ["spacecraft_id", "subject_id"]}] ++
              Enum.map(
                ~w(resource_pressure_status resource_pressure_types projected_downlink_shortfall_mb
                   first_resource_pressure_ground_station_id first_resource_pressure_activity_id),
                &{&1, [&1]}
              ),
          report: %{
            fields: %{
              "schema_contract" => "resource_projection_report.v1",
              "model" => "preserved_resource_projection_rows"
            },
            rows: nil,
            extra: &split_rows/2
          }
        }
      },
      planner: %{keys: report_keys, order: :key_major, summary_keys: flow_keys}
    }
  end

  ## Review rows

  defp split_rows(rows, _source) do
    {projected, invalid_activities, invalid_summaries} =
      Enum.reduce(rows, {[], [], []}, fn row, {projected, activities, summaries} ->
        cond do
          invalid?(row, "invalid_activity_input", "review_invalid_resource_projection_input") ->
            {projected, [row | activities], summaries}

          invalid?(
            row,
            "invalid_resource_summary_input",
            "review_invalid_resource_projection_summary"
          ) ->
            {projected, activities, [row | summaries]}

          true ->
            {[row | projected], activities, summaries}
        end
      end)
      |> then(fn lists ->
        lists |> Tuple.to_list() |> Enum.map(&Enum.reverse/1) |> List.to_tuple()
      end)

    %{
      "projected_resources" => projected,
      "invalid_activity_inputs" => invalid_activities,
      "invalid_resource_summary_inputs" => invalid_summaries,
      "row_count" => length(rows),
      "projected_resource_count" => length(projected),
      "invalid_activity_input_count" => length(invalid_activities),
      "invalid_resource_summary_input_count" => length(invalid_summaries),
      "invalid_activity_input_ids" => input_ids(invalid_activities, "activity_id"),
      "invalid_resource_summary_input_ids" => input_ids(invalid_summaries, "resource_summary_id"),
      "resource_pressure_status_counts" =>
        Orbital.Lineage.Aggregate.token_frequencies(
          Enum.map(projected, & &1["resource_pressure_status"])
        )
    }
  end

  defp invalid?(row, flag, action),
    do: row[flag] == true or row["required_operator_action"] == action or row["action"] == action

  defp input_ids(inputs, primary_key),
    do: Enum.map(inputs, &(&1[primary_key] || &1["subject_id"]))

  ## Flow summaries

  defp from_flow_summary(%{"projected_resources" => resources} = summary)
       when is_list(resources) do
    if summary["schema_contract"] == "resource_projection_flow_summary.v1",
      do: report_from_flow_summary(summary)
  end

  defp from_flow_summary(_summary), do: nil

  defp report_from_flow_summary(summary) do
    flow = Map.get(summary, "activity_resource_flow", [])
    projected = summary |> Map.get("projected_resources", []) |> enrich(flow)
    invalid_activities = Map.get(summary, "invalid_activity_inputs", [])
    invalid_summaries = Map.get(summary, "invalid_resource_summary_inputs", [])

    %{
      "schema_contract" => "resource_projection_report.v1",
      "source_artifact_type" => "resource_projection_flow_summary.v1",
      "source_flow_summary_model" => Map.get(summary, "model"),
      "projected_resources" => projected,
      "invalid_activity_inputs" => invalid_activities,
      "invalid_resource_summary_inputs" => invalid_summaries,
      "projected_resource_count" => count(summary, "projected_resource_count", projected),
      "invalid_activity_input_count" =>
        count(summary, "invalid_activity_input_count", invalid_activities),
      "invalid_resource_summary_input_count" =>
        count(summary, "invalid_resource_summary_input_count", invalid_summaries),
      "activity_resource_flow" => flow,
      "model_limits" => Map.get(summary, "model_limits"),
      "assumptions" => Map.get(summary, "assumptions"),
      "provenance" => Map.get(summary, "provenance"),
      "trust_boundary" => Map.get(summary, "trust_boundary")
    }
    |> Map.merge(Map.new(@pressure_fields, &{&1, Map.get(summary, &1)}))
    |> Encoding.compact_map()
  end

  defp count(summary, field, rows) when is_list(rows) do
    case Common.numeric_report_count(summary, field) do
      0 -> length(rows)
      count -> count
    end
  end

  defp enrich(projected, flow) when is_list(projected) and is_list(flow) do
    Enum.map(projected, fn row ->
      case pressure_flow_row(row, flow) do
        nil ->
          row

        %{} = flow_row ->
          row
          |> Map.put_new("first_resource_pressure_ground_station_id", station_id(flow_row))
          |> Map.put_new("source_window_id", flow_row["source_window_id"])
          |> Map.put_new("source_window_type", flow_row["source_window_type"])
          |> Map.put_new("source_window", flow_row["source_window"])
          |> Encoding.compact_map()
      end
    end)
  end

  defp enrich(projected, _flow), do: projected

  defp pressure_flow_row(row, flow) do
    activity_id = row["first_resource_pressure_activity_id"]

    Enum.find(flow, fn flow_row ->
      (activity_id not in [nil, ""] and flow_row["activity_id"] == activity_id) or
        positive_number?(flow_row["downlink_shortfall_mb"])
    end)
  end

  defp positive_number?(value), do: is_number(value) and value > 0.0

  defp station_id(flow_row) do
    ValueEncoding.stable_id_or_nil(
      flow_row["ground_station_id"] || flow_row["station_id"] || window_station_id(flow_row)
    )
  end

  defp window_station_id(%{"source_window" => %{} = window}),
    do: Enum.find_value(["ground_station_id", "station_id", "id"], &Map.get(window, &1))

  defp window_station_id(_flow_row), do: nil
end
