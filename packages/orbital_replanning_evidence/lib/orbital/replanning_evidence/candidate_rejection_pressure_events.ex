defmodule Orbital.ReplanningEvidence.CandidateRejectionPressureEvents do
  @moduledoc false

  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.ReplanningEvidence.PressureEvent

  @fields ~w(rejection_status primary_rejection_reason rejection_reasons violated_constraint
             required_margin actual_margin required_operator_action)

  # Row fields that fall back to the row's `activity_context`.
  @context_fields ~w(scenario_id target_id ground_station_id source_window_id source_window_type)

  def pressure_branch(row, source_path, index),
    do: PressureEvent.branch(spec(), row, source_path, index)

  def pressure_event(row, source_path), do: PressureEvent.event(spec(), row, source_path)

  def candidate_id(row) do
    row["candidate_id"] ||
      row["activity_id"] ||
      get_in(row, ["source_candidate_rejection", "candidate_id"]) ||
      get_in(row, ["source_candidate_rejection", "activity_id"])
  end

  defp spec do
    %{
      type: "candidate_rejection_pressure",
      scope: "candidate_rejection",
      reason: "candidate_rejection_review",
      reviewable: &reviewable?/1,
      fields: @fields,
      extra: &extra/1,
      key: [&candidate_id/1],
      identity: [&candidate_id/1, "activity_id", "id"],
      prefixes: {"derived_candidate_rejection_pressure_", "Derived candidate-rejection review "}
    }
  end

  defp reviewable?(row) do
    ScalarValues.stable_id_string?(candidate_id(row)) and
      row["rejection_status"] == "rejected" and
      row["reviewable"] == true and
      row["required_operator_action"] == "review_candidate_rejection"
  end

  defp extra(row) do
    context =
      Map.new(@context_fields, &{&1, row[&1] || get_in(row, ["activity_context", &1])})

    Map.merge(context, %{
      "candidate_id" => candidate_id(row),
      "activity_id" => row["activity_id"] || candidate_id(row),
      "activity_type" => row["activity_type"] || row["type"],
      "source_candidate_rejection" => Map.get(row, "source_candidate_rejection", row)
    })
  end
end
