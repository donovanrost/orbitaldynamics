defmodule Orbital.ReplanningEvidence.CandidateDiffPressureEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport, only: [put_if_present: 3]

  alias Orbital.Artifact.Encoding
  alias Orbital.CampaignEvidence.{ActivityTiming, CandidateDiffMetadata, ScalarValues}
  alias Orbital.ReplanningEvidence.PressureEvent
  alias Orbital.ReplanningEvidence.PressureSupport

  # Row fields a candidate-diff review row carries (besides `id` and `type`), and which of them the
  # pressure event copies unchanged.
  @row_fields ~w(activity_id activity_type scenario_id target_id source_target_id source_target
                 target_latitude_deg target_longitude_deg target_minimum_elevation_deg
                 target_priority target_priority_source target_priority_objective_ids
                 target_priority_objective_type ground_station_id direction source_window_id
                 source_window_type replacement_source_window_id starts_at_s ends_at_s
                 invalidated_candidate_id replacement_candidate_id invalidated_reason
                 semantic_change_reasons semantic_change_details changed_fields
                 candidate_diff_changed_fields candidate_diff_changed_field_count
                 candidate_diff_match_status candidate_budget_match_status
                 budget_dropped_candidate_ids required_operator_action)
  @event_fields @row_fields --
                  ~w(activity_id activity_type starts_at_s ends_at_s invalidated_candidate_id
                     replacement_candidate_id)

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
      |> PressureSupport.put_row_fallbacks(row, [{"id", "activity_id"} | @row_fields])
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

  def pressure_branch(row, source_path, index),
    do: PressureEvent.branch(spec(), row, source_path, index)

  def pressure_event(row, source_path), do: PressureEvent.event(spec(), row, source_path)

  def replacement_candidate_id(row) do
    row["replacement_candidate_id"] ||
      get_in(row, ["source_candidate_diff", "replacement_candidate_id"]) ||
      get_in(row, ["candidate_diff", "replacement_candidate_id"])
  end

  defp spec do
    %{
      type: "candidate_diff_replacement",
      scope: "candidate_diff",
      reason: "candidate_diff_replacement",
      reviewable: &ScalarValues.stable_id_string?(replacement_candidate_id(&1)),
      fields: @event_fields,
      extra: &extra/1,
      key: [&replacement_candidate_id/1],
      identity: [
        &replacement_candidate_id/1,
        "invalidated_candidate_id",
        "activity_id",
        "id"
      ],
      prefixes: {"derived_candidate_diff_replacement_", "Derived candidate-diff replacement "}
    }
  end

  defp extra(row) do
    %{
      "replacement_candidate_id" => replacement_candidate_id(row),
      "invalidated_candidate_id" => row["invalidated_candidate_id"] || row["id"],
      "activity_id" => row["activity_id"] || row["id"],
      "activity_type" => row["activity_type"] || row["type"],
      "starts_at_s" => ActivityTiming.activity_raw_start(row),
      "ends_at_s" => ActivityTiming.activity_raw_end(row),
      "source_candidate_diff" => Map.get(row, "source_candidate_diff", row)
    }
    |> Map.merge(CandidateDiffMetadata.scoped_context(row))
  end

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

  defp evidence_fields,
    do: ["id", "type" | @row_fields] ++ CandidateDiffMetadata.scoped_context_fields()
end
