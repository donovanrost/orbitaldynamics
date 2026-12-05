defmodule OrbitalDynamics.CampaignPlanner.CandidateRefreshOperationalFeedback do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ValueEncoding
  alias OrbitalDynamics.CampaignEvidence.Feedback.Normalization

  def feedback(%{} = candidate_refresh) do
    candidate_refresh
    |> Map.get("operational_feedback", %{})
    |> Normalization.normalize()
  end

  def feedback(_candidate_refresh) do
    Normalization.normalize(%{})
  end

  def metadata(%{} = candidate_refresh) do
    %{
      "source_report_contract" => "candidate_refresh.v1",
      "source_report_count" => 1,
      "source_refresh_id" => Map.get(candidate_refresh, "refresh_id"),
      "source_snapshot_id" => Map.get(candidate_refresh, "snapshot_id"),
      "source_candidate_count" => length(Map.get(candidate_refresh, "candidate_activities", [])),
      "source_invalidated_candidate_count" =>
        length(Map.get(candidate_refresh, "invalidated_candidates", [])),
      "source_operational_feedback_provenance" =>
        get_in(candidate_refresh, ["provenance", "operational_feedback"])
    }
    |> ValueEncoding.compact_map()
  end

  def metadata(_candidate_refresh), do: %{}
end
