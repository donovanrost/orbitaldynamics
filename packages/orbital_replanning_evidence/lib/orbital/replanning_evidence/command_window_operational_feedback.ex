defmodule Orbital.ReplanningEvidence.CommandWindowOperationalFeedback do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.Feedback.TrustBoundaries

  alias Orbital.{
    CampaignEvidence.ActivityTiming,
    ReplanningEvidence.CommandActivityClassification,
    ReplanningEvidence.FeedbackNumericValues,
    CampaignEvidence.ProviderResultValues,
    ReplanningEvidence.RealizedActivitySuccessValues,
    ReplanningEvidence.RealizedFeedbackAggregation,
    CampaignEvidence.RealizedFeedbackContext
  }

  def from_reports(reports_with_sources) do
    reports_with_sources
    |> rows()
    |> from_rows()
  end

  def rows(reports_with_sources) do
    reports_with_sources
    |> Enum.flat_map(fn {_source_path, report} ->
      trust_boundary =
        Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"])

      report
      |> Map.get("rows", [])
      |> Enum.map(&Encoding.stringify_keys/1)
      |> Enum.map(&Map.put_new(&1, "_source_report_trust_boundary", trust_boundary))
    end)
    |> Enum.filter(&feedback_row?/1)
  end

  def from_rows(rows) do
    rates = RealizedFeedbackAggregation.activity_average(rows, &success_value/1)

    case rates do
      rates when map_size(rates) > 0 -> %{"command_success_rate" => rates}
      _rates -> %{}
    end
  end

  def source(%{"source_command_window" => %{} = source} = row)
      when map_size(source) > 0 do
    {row(source, row), "source_command_window"}
  end

  def source(row), do: {row(row, row), "command_window_review"}

  def operator_review_rows(rows) do
    rows
    |> Enum.filter(&(&1["review_type"] == "command_window_review"))
    |> Enum.map(fn row ->
      row(Map.get(row, "source_command_window", row), row)
    end)
  end

  def review_row?(row) do
    (row["source_review_type"] == "command_window_review" or
       row["review_type"] == "command_window_review" or
       row["import_action"] == "review_command_window") and
      pressure_event(row, "candidate") != nil
  end

  def row(source, row) do
    source
    |> Encoding.stringify_keys()
    |> put_default_if_present("activity_id", row["activity_id"])
    |> put_default_if_present("id", row["activity_id"])
    |> put_default_if_present("type", row["activity_type"])
    |> put_default_if_present("scenario_id", row["scenario_id"])
    |> put_default_if_present("timeline_id", row["timeline_id"])
    |> put_default_if_present("starts_at_s", row["starts_at_s"])
    |> put_default_if_present("ends_at_s", row["ends_at_s"])
    |> put_default_if_present("direction", row["direction"])
    |> put_default_if_present("ground_station_id", row["ground_station_id"])
    |> put_default_if_present("station_id", row["station_id"])
    |> put_default_if_present("command_success_factor", row["command_success_factor"])
    |> put_default_if_present("command_success", row["command_success"])
    |> put_default_if_present("command_result", row["command_result"])
    |> put_default_if_present("required_operator_action", row["required_operator_action"])
    |> put_default_if_present("scheduler_handoff_status", row["scheduler_handoff_status"])
    |> put_default_if_present("trust_boundary", row["trust_boundary"])
    |> put_default_if_present("provenance", row["provenance"])
    |> put_default_if_present("station_availability", row["station_availability"])
    |> put_default_if_present("station_contention_status", row["station_contention_status"])
    |> put_default_if_present("station_calendar_entry_id", row["station_calendar_entry_id"])
    |> put_default_if_present(
      "station_calendar_provider_id",
      row["station_calendar_provider_id"]
    )
    |> put_default_if_present(
      "station_calendar_provider_entry_id",
      row["station_calendar_provider_entry_id"]
    )
    |> put_default_if_present("station_calendar_directions", row["station_calendar_directions"])
    |> put_default_if_present("station_calendar_status", row["station_calendar_status"])
    |> put_default_if_present(
      "station_calendar_trust_boundary_status",
      row["station_calendar_trust_boundary_status"]
    )
    |> put_default_if_present("station_reservation_id", row["station_reservation_id"])
    |> put_default_if_present("station_reserved_by", row["station_reserved_by"])
    |> put_default_if_present("station_reservation_status", row["station_reservation_status"])
    |> put_default_if_present(
      "station_reservation_match_status",
      row["station_reservation_match_status"]
    )
    |> put_feedback_weight_fields(row)
  end

  defp put_default_if_present(map, _field, value) when value in [nil, "", [], %{}], do: map

  defp put_default_if_present(map, field, value) do
    case Map.get(map, field) do
      existing when existing in [nil, ""] -> Map.put(map, field, value)
      _existing -> map
    end
  end

  defp put_feedback_weight_fields(event, source) do
    [
      "feedback_weight",
      "feedback_weight_source",
      "feedback_sample_weight",
      "feedback_sample_weight_source",
      "sample_weight",
      "sample_weight_source",
      "confidence_weight",
      "confidence_weight_source"
    ]
    |> Enum.reduce(event, fn field, acc -> put_if_present(acc, field, source[field]) end)
  end

  defp put_if_present(map, _key, value) when value in [nil, ""], do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)

  def feedback_row?(row) do
    CommandActivityClassification.command?(row) and
      RealizedFeedbackContext.activity_id(row) not in [nil, ""] and
      not is_nil(success_value(row))
  end

  def success_value(row) do
    case FeedbackNumericValues.unit_interval_number_or_nil(row["command_success_factor"]) do
      value when is_number(value) -> value
      _value -> RealizedActivitySuccessValues.command(row)
    end
  end

  def pressure_branch(row, source_path, index) do
    case pressure_event(row, source_path) do
      nil ->
        []

      event ->
        [
          %{
            "id" => pressure_branch_id(row, index),
            "label" => "Derived command-window feedback #{pressure_identity(row, index)}",
            "events" => [event],
            "metadata" => %{"derived_source" => source_path}
          }
        ]
    end
  end

  def pressure_event(row, source_path) do
    with value when is_number(value) <- success_value(row),
         true <- value < 1.0,
         activity_id when activity_id not in [nil, ""] <- RealizedFeedbackContext.activity_id(row) do
      %{
        "type" => "command_success_feedback",
        "activity_id" => activity_id,
        "scenario_id" => row["scenario_id"],
        "starts_at_s" => ActivityTiming.activity_raw_start(row) || 0.0,
        "ends_at_s" => ActivityTiming.activity_raw_end(row),
        "command_success_factor" => FeedbackNumericValues.clamp_unit_interval(value),
        "command_result" => ProviderResultValues.artifact_value(row["command_result"]),
        "required_operator_action" => row["required_operator_action"],
        "scheduler_handoff_status" => row["scheduler_handoff_status"],
        "timeline_id" => RealizedFeedbackContext.explicit_timeline_id(row),
        "direction" => row["direction"],
        "ground_station_id" => row["ground_station_id"] || row["station_id"],
        "station_id" => row["station_id"],
        "station_availability" => row["station_availability"],
        "station_contention_status" => row["station_contention_status"],
        "station_calendar_entry_id" => row["station_calendar_entry_id"],
        "station_calendar_provider_id" => row["station_calendar_provider_id"],
        "station_calendar_provider_entry_id" => row["station_calendar_provider_entry_id"],
        "station_calendar_directions" => row["station_calendar_directions"],
        "station_calendar_status" => row["station_calendar_status"],
        "station_calendar_trust_boundary_status" => row["station_calendar_trust_boundary_status"],
        "station_reservation_id" => row["station_reservation_id"],
        "station_reserved_by" => row["station_reserved_by"],
        "station_reservation_status" => row["station_reservation_status"],
        "station_reservation_match_status" => row["station_reservation_match_status"],
        "derivation_reasons" => pressure_reasons(row),
        "feedback_source" => source_path,
        "feedback_scope" => "command_window",
        "feedback_key" => activity_id,
        "trust_boundary" => operator_review_trust_boundary(row)
      }
      |> put_feedback_weight_fields(row)
      |> Encoding.compact_map()
    else
      _missing -> nil
    end
  end

  def feedback_trust_boundaries(rows) do
    command_boundaries =
      rows
      |> Enum.reduce(%{}, fn row, boundaries ->
        activity_id = RealizedFeedbackContext.activity_id(row)
        trust_boundary = feedback_trust_boundary(row)

        if activity_id in [nil, ""] or trust_boundary in [nil, ""] do
          boundaries
        else
          put_feedback_trust_boundary(
            boundaries,
            "command_success_rate",
            activity_id,
            [trust_boundary]
          )
        end
      end)
      |> Map.get("command_success_rate")

    case command_boundaries do
      %{} = boundaries -> %{"command_success_rate" => boundaries}
      _boundaries -> nil
    end
  end

  defp put_feedback_trust_boundary(boundaries, field, key, trust_boundaries) do
    TrustBoundaries.put_boundary(boundaries, field, key, trust_boundaries)
  end

  defp operator_review_trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  defp feedback_trust_boundary(row) do
    row["trust_boundary"] ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  defp pressure_reasons(row) do
    ["command_window_review_feedback"]
    |> Kernel.++(ProviderResultValues.values(row["command_result"]))
    |> Kernel.++([
      row["required_operator_action"],
      row["station_availability"],
      row["station_calendar_status"],
      row["station_reservation_match_status"]
    ])
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end

  defp pressure_branch_id(row, index),
    do: "derived_command_window_feedback_#{pressure_identity(row, index)}"

  defp pressure_identity(row, index) do
    [
      RealizedFeedbackContext.activity_id(row),
      RealizedFeedbackContext.explicit_timeline_id(row),
      row["id"],
      index
    ]
    |> Enum.find(&(&1 not in [nil, ""]))
    |> Branch.fragment()
  end
end
