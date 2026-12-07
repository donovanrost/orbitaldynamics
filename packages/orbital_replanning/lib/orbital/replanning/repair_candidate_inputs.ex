defmodule Orbital.Replanning.RepairCandidateInputs do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    CampaignEvidence.ActivityIdentity,
    CampaignEvidence.ActivityTiming,
    CampaignEvidence.DownlinkActivityNormalization,
    CampaignEvidence.PriorActivityContext,
    ReplanningEvidence.RepairSourceReports,
    CampaignEvidence.ScalarValues
  }

  def candidates(prior_plan, nil) do
    prior_plan
    |> PriorActivityContext.candidate_activities()
    |> normalize_candidates()
  end

  def candidates(_prior_plan, %{} = candidate_refresh) do
    suppressed_candidate_ids = suppressed_candidate_ids(candidate_refresh)

    candidate_refresh
    |> Map.get("candidate_activities", [])
    |> normalize_candidates()
    |> Enum.reject(&MapSet.member?(suppressed_candidate_ids, activity_id(&1)))
  end

  def suppressed_candidate_ids(candidate_refresh) do
    candidate_refresh
    |> contact_suppressed_candidate_ids()
    |> MapSet.union(contact_allocation_unusable_candidate_ids(candidate_refresh))
    |> MapSet.union(refresh_budget_dropped_candidate_ids(candidate_refresh))
    |> MapSet.union(resource_suppressed_candidate_ids(candidate_refresh))
  end

  def suppressed_candidate_activities(nil), do: []

  def suppressed_candidate_activities(%{} = candidate_refresh) do
    suppressed_candidate_ids = suppressed_candidate_ids(candidate_refresh)

    case Map.get(candidate_refresh, "candidate_activities") do
      rows when is_list(rows) ->
        rows
        |> Enum.filter(&is_map/1)
        |> Enum.map(&Encoding.stringify_keys/1)
        |> Enum.filter(&MapSet.member?(suppressed_candidate_ids, activity_id(&1)))

      _rows ->
        []
    end
  end

  def contact_suppressed_candidate_ids(candidate_refresh) do
    candidate_refresh
    |> RepairSourceReports.contact_filter()
    |> case do
      %{"suppressed_candidates" => rows} when is_list(rows) ->
        rows
        |> Enum.map(&Encoding.stringify_keys/1)
        |> Enum.map(&contact_filter_contact_id/1)
        |> Enum.reject(&(&1 in [nil, ""]))
        |> MapSet.new()

      _report ->
        MapSet.new()
    end
  end

  def resource_suppressed_candidate_ids(candidate_refresh) do
    candidate_refresh
    |> RepairSourceReports.resource_filter()
    |> case do
      %{"suppressed_candidates" => rows} when is_list(rows) ->
        rows
        |> Enum.map(&Encoding.stringify_keys/1)
        |> Enum.map(&resource_filter_candidate_id/1)
        |> Enum.reject(&(&1 in [nil, ""]))
        |> MapSet.new()

      _report ->
        MapSet.new()
    end
  end

  def contact_allocation_unusable_candidate_ids(candidate_refresh) do
    candidate_refresh
    |> RepairSourceReports.contact_allocation()
    |> case do
      %{"rows" => rows} when is_list(rows) ->
        rows
        |> Enum.map(&Encoding.stringify_keys/1)
        |> Enum.map(&normalize_contact_allocation_row/1)
        |> Enum.filter(&contact_allocation_unusable_candidate?/1)
        |> Enum.map(&Map.get(&1, "contact_id"))
        |> Enum.reject(&(&1 in [nil, ""]))
        |> MapSet.new()

      _report ->
        MapSet.new()
    end
  end

  def refresh_budget_dropped_candidate_ids(candidate_refresh) do
    candidate_refresh
    |> RepairSourceReports.refresh_budget()
    |> case do
      %{} = report ->
        report
        |> Map.get("dropped_candidate_ids", [])
        |> List.wrap()
        |> Enum.reject(&(&1 in [nil, ""]))
        |> MapSet.new()

      _report ->
        MapSet.new()
    end
  end

  def contact_intents(nil), do: []

  def contact_intents(%{} = candidate_refresh) do
    candidate_refresh
    |> Map.get("contact_intents", [])
    |> Enum.map(&Encoding.stringify_keys/1)
  end

  def resource_summaries(nil), do: []

  def resource_summaries(%{} = candidate_refresh) do
    candidate_refresh
    |> Map.get("resource_summaries", [])
    |> Enum.map(&Encoding.stringify_keys/1)
  end

  defp normalize_candidates(activities) do
    activities
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.map(&DownlinkActivityNormalization.normalize/1)
    |> sort_candidate_activities()
  end

  defp sort_candidate_activities(activities) do
    Enum.sort_by(
      activities,
      &{ActivityTiming.activity_start(&1), ActivityIdentity.activity_id(&1)}
    )
  end

  defp activity_id(activity) do
    ActivityIdentity.activity_id(activity)
  end

  defp contact_filter_contact_id(row) do
    row["contact_id"] || row["id"] || row["activity_id"]
  end

  defp resource_filter_candidate_id(row) do
    row["activity_id"] || row["contact_id"] || row["id"]
  end

  defp normalize_contact_allocation_row(row) do
    row
    |> normalize_contact_allocation_status_field("allocation_status")
    |> normalize_contact_allocation_status_field("effective_allocation_status")
    |> normalize_contact_allocation_status_field("review_status")
    |> normalize_contact_allocation_status_field("approval_status")
    |> normalize_contact_allocation_policy_decision()
  end

  defp normalize_contact_allocation_status_field(row, field) do
    case Map.get(row, field) do
      value when value in [nil, ""] -> row
      value -> Map.put(row, field, ScalarValues.normalized_status_token(value))
    end
  end

  defp normalize_contact_allocation_policy_decision(%{"policy_decision" => %{} = decision} = row) do
    decision =
      decision
      |> Encoding.stringify_keys()
      |> normalize_contact_allocation_status_field("classification")

    Map.put(row, "policy_decision", decision)
  end

  defp normalize_contact_allocation_policy_decision(row), do: row

  defp contact_allocation_unusable_candidate?(row) do
    contact_allocation_effective_status(row) in ["deferred", "blocked", "policy_blocked"]
  end

  defp contact_allocation_effective_status(row) do
    Map.get(row, "effective_allocation_status") || Map.get(row, "allocation_status")
  end
end
