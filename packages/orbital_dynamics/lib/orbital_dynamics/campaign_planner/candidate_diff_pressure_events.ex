defmodule OrbitalDynamics.CampaignPlanner.CandidateDiffPressureEvents do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{
    ActivityTiming,
    CandidateDiffMetadata,
    ScalarValues
  }

  def source(%{"source_candidate_diff" => %{} = source} = row)
      when map_size(source) > 0 do
    {review_row(source, row), "source_candidate_diff"}
  end

  def source(row),
    do: {review_row(row, row), "candidate_diff_review"}

  def review_row(source, row) do
    candidate_diff =
      source
      |> Encoding.stringify_keys()
      |> put_row_fallback(row, "id", "activity_id")
      |> put_row_fallback(row, "activity_id")
      |> put_row_fallback(row, "activity_type")
      |> put_row_fallback(row, "scenario_id")
      |> put_row_fallback(row, "target_id")
      |> put_row_fallback(row, "source_target_id")
      |> put_row_fallback(row, "source_target")
      |> put_row_fallback(row, "target_latitude_deg")
      |> put_row_fallback(row, "target_longitude_deg")
      |> put_row_fallback(row, "target_minimum_elevation_deg")
      |> put_row_fallback(row, "target_priority")
      |> put_row_fallback(row, "target_priority_source")
      |> put_row_fallback(row, "target_priority_objective_ids")
      |> put_row_fallback(row, "target_priority_objective_type")
      |> put_row_fallback(row, "ground_station_id")
      |> put_row_fallback(row, "direction")
      |> put_row_fallback(row, "source_window_id")
      |> put_row_fallback(row, "source_window_type")
      |> put_row_fallback(row, "replacement_source_window_id")
      |> put_row_fallback(row, "starts_at_s")
      |> put_row_fallback(row, "ends_at_s")
      |> put_row_fallback(row, "invalidated_candidate_id")
      |> put_row_fallback(row, "replacement_candidate_id")
      |> put_row_fallback(row, "invalidated_reason")
      |> put_row_fallback(row, "semantic_change_reasons")
      |> put_row_fallback(row, "semantic_change_details")
      |> put_row_fallback(row, "changed_fields")
      |> put_row_fallback(row, "candidate_diff_changed_fields")
      |> put_row_fallback(row, "candidate_diff_changed_field_count")
      |> put_row_fallback(row, "candidate_diff_match_status")
      |> put_row_fallback(row, "candidate_budget_match_status")
      |> put_row_fallback(row, "budget_dropped_candidate_ids")
      |> put_row_fallback(row, "required_operator_action")
      |> put_changed_fields()

    candidate_diff
    |> put_if_present(
      "source_candidate_diff",
      enriched_source_candidate_diff(row["source_candidate_diff"], candidate_diff)
    )
  end

  def review_row?(row) do
    (row["source_review_type"] == "candidate_diff_review" or
       row["review_type"] == "candidate_diff_review" or
       row["import_action"] == "review_candidate_diff") and
      ScalarValues.stable_id_string?(replacement_candidate_id(row))
  end

  def pressure_branch(row, source_path, index) do
    case pressure_event(row, source_path) do
      nil ->
        []

      event ->
        identity = pressure_identity(row, index)

        [
          %{
            "id" => "derived_candidate_diff_replacement_#{identity}",
            "label" => "Derived candidate-diff replacement #{identity}",
            "events" => [event],
            "metadata" => %{"derived_source" => source_path}
          }
        ]
    end
  end

  def pressure_event(row, source_path) do
    replacement_id = replacement_candidate_id(row)

    if ScalarValues.stable_id_string?(replacement_id) do
      %{
        "type" => "candidate_diff_replacement",
        "replacement_candidate_id" => replacement_id,
        "invalidated_candidate_id" => row["invalidated_candidate_id"] || row["id"],
        "activity_id" => row["activity_id"] || row["id"],
        "activity_type" => row["activity_type"] || row["type"],
        "scenario_id" => row["scenario_id"],
        "target_id" => row["target_id"],
        "source_target_id" => row["source_target_id"],
        "source_target" => row["source_target"],
        "target_latitude_deg" => row["target_latitude_deg"],
        "target_longitude_deg" => row["target_longitude_deg"],
        "target_minimum_elevation_deg" => row["target_minimum_elevation_deg"],
        "target_priority" => row["target_priority"],
        "target_priority_source" => row["target_priority_source"],
        "target_priority_objective_ids" => row["target_priority_objective_ids"],
        "target_priority_objective_type" => row["target_priority_objective_type"],
        "ground_station_id" => row["ground_station_id"],
        "direction" => row["direction"],
        "starts_at_s" => ActivityTiming.activity_raw_start(row),
        "ends_at_s" => ActivityTiming.activity_raw_end(row),
        "source_window_id" => row["source_window_id"],
        "source_window_type" => row["source_window_type"],
        "replacement_source_window_id" => row["replacement_source_window_id"],
        "invalidated_reason" => row["invalidated_reason"],
        "semantic_change_reasons" => row["semantic_change_reasons"],
        "semantic_change_details" => row["semantic_change_details"],
        "changed_fields" => row["changed_fields"],
        "candidate_diff_changed_fields" => row["candidate_diff_changed_fields"],
        "candidate_diff_changed_field_count" => row["candidate_diff_changed_field_count"],
        "candidate_diff_match_status" => row["candidate_diff_match_status"],
        "candidate_budget_match_status" => row["candidate_budget_match_status"],
        "budget_dropped_candidate_ids" => row["budget_dropped_candidate_ids"],
        "required_operator_action" => row["required_operator_action"],
        "derivation_reasons" => ["candidate_diff_replacement"],
        "feedback_source" => source_path,
        "feedback_scope" => "candidate_diff",
        "feedback_key" => replacement_id,
        "trust_boundary" => operator_review_trust_boundary(row),
        "source_candidate_diff" => Map.get(row, "source_candidate_diff", row)
      }
      |> Map.merge(CandidateDiffMetadata.scoped_context(row))
      |> Encoding.compact_map()
    end
  end

  def replacement_candidate_id(row) do
    row["replacement_candidate_id"] ||
      get_in(row, ["source_candidate_diff", "replacement_candidate_id"]) ||
      get_in(row, ["candidate_diff", "replacement_candidate_id"])
  end

  defp put_row_fallback(source, row, field) do
    put_operator_review_row_fallback(source, row, field, nil)
  end

  defp put_row_fallback(source, row, field, row_field) do
    put_operator_review_row_fallback(source, row, field, row_field)
  end

  defp operator_review_trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  defp put_operator_review_row_fallback(source, row, field, row_field) do
    row_field = row_field || field

    case Map.get(source, field) do
      value when value in [nil, ""] -> put_if_present(source, field, row[row_field])
      _value -> source
    end
  end

  defp put_if_present(map, _key, value) when value in [nil, ""], do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)

  defp enriched_source_candidate_diff(%{} = source_candidate_diff, candidate_diff) do
    source_candidate_diff
    |> Encoding.stringify_keys()
    |> Map.merge(Map.take(candidate_diff, evidence_fields()))
    |> Encoding.compact_map()
  end

  defp enriched_source_candidate_diff(_source_candidate_diff, _candidate_diff), do: nil

  defp put_changed_fields(row) do
    case changed_fields(row) do
      [] ->
        row

      fields ->
        row
        |> Map.put("changed_fields", fields)
        |> Map.put("candidate_diff_changed_fields", fields)
        |> Map.put("candidate_diff_changed_field_count", length(fields))
    end
  end

  defp changed_fields(row) do
    row
    |> Map.get("candidate_diff_changed_fields", Map.get(row, "changed_fields"))
    |> List.wrap()
    |> Enum.concat(semantic_change_detail_fields(row["semantic_change_details"]))
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp semantic_change_detail_fields(details) do
    details
    |> List.wrap()
    |> Enum.map(&Map.get(&1, "field"))
  end

  defp evidence_fields do
    [
      "id",
      "type",
      "activity_id",
      "activity_type",
      "scenario_id",
      "target_id",
      "source_target_id",
      "source_target",
      "target_latitude_deg",
      "target_longitude_deg",
      "target_minimum_elevation_deg",
      "target_priority",
      "target_priority_source",
      "target_priority_objective_ids",
      "target_priority_objective_type",
      "ground_station_id",
      "direction",
      "source_window_id",
      "source_window_type",
      "replacement_source_window_id",
      "starts_at_s",
      "ends_at_s",
      "invalidated_candidate_id",
      "replacement_candidate_id",
      "invalidated_reason",
      "semantic_change_reasons",
      "semantic_change_details",
      "changed_fields",
      "candidate_diff_changed_fields",
      "candidate_diff_changed_field_count",
      "candidate_diff_match_status",
      "candidate_budget_match_status",
      "budget_dropped_candidate_ids",
      "required_operator_action"
      | CandidateDiffMetadata.scoped_context_fields()
    ]
  end

  defp pressure_identity(row, index) do
    [
      replacement_candidate_id(row),
      row["invalidated_candidate_id"],
      row["activity_id"],
      row["id"],
      index
    ]
    |> Enum.find(&(&1 not in [nil, ""]))
    |> Branch.fragment()
  end
end
