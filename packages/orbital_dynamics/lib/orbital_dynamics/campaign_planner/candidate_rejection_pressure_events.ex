defmodule OrbitalDynamics.CampaignPlanner.CandidateRejectionPressureEvents do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  def pressure_branch(row, source_path, index) do
    case pressure_event(row, source_path) do
      nil ->
        []

      event ->
        identity = pressure_identity(row, index)

        [
          %{
            "id" => "derived_candidate_rejection_pressure_#{identity}",
            "label" => "Derived candidate-rejection review #{identity}",
            "events" => [event],
            "metadata" => %{"derived_source" => source_path}
          }
        ]
    end
  end

  def pressure_event(row, source_path) do
    candidate_id = candidate_id(row)

    if ScalarValues.stable_id_string?(candidate_id) and reviewable?(row) do
      %{
        "type" => "candidate_rejection_pressure",
        "candidate_id" => candidate_id,
        "activity_id" => row["activity_id"] || candidate_id,
        "activity_type" => row["activity_type"] || row["type"],
        "scenario_id" => row["scenario_id"] || get_in(row, ["activity_context", "scenario_id"]),
        "target_id" => row["target_id"] || get_in(row, ["activity_context", "target_id"]),
        "ground_station_id" =>
          row["ground_station_id"] || get_in(row, ["activity_context", "ground_station_id"]),
        "source_window_id" =>
          row["source_window_id"] || get_in(row, ["activity_context", "source_window_id"]),
        "source_window_type" =>
          row["source_window_type"] || get_in(row, ["activity_context", "source_window_type"]),
        "rejection_status" => row["rejection_status"],
        "primary_rejection_reason" => row["primary_rejection_reason"],
        "rejection_reasons" => row["rejection_reasons"],
        "violated_constraint" => row["violated_constraint"],
        "required_margin" => row["required_margin"],
        "actual_margin" => row["actual_margin"],
        "required_operator_action" => row["required_operator_action"],
        "derivation_reasons" => ["candidate_rejection_review"],
        "feedback_source" => source_path,
        "feedback_scope" => "candidate_rejection",
        "feedback_key" => candidate_id,
        "trust_boundary" => operator_review_trust_boundary(row),
        "source_candidate_rejection" => Map.get(row, "source_candidate_rejection", row)
      }
      |> Encoding.compact_map()
    end
  end

  def candidate_id(row) do
    row["candidate_id"] ||
      row["activity_id"] ||
      get_in(row, ["source_candidate_rejection", "candidate_id"]) ||
      get_in(row, ["source_candidate_rejection", "activity_id"])
  end

  defp reviewable?(row) do
    row["rejection_status"] == "rejected" and
      row["reviewable"] == true and
      row["required_operator_action"] == "review_candidate_rejection"
  end

  defp pressure_identity(row, index) do
    [
      candidate_id(row),
      row["activity_id"],
      row["id"],
      index
    ]
    |> Enum.find(&(&1 not in [nil, ""]))
    |> Branch.fragment()
  end

  defp operator_review_trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end
end
