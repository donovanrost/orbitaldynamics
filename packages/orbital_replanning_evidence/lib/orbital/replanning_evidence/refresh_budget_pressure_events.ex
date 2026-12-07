defmodule Orbital.ReplanningEvidence.RefreshBudgetPressureEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport, only: [put_if_present: 3]

  alias Orbital.Artifact.Encoding
  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.ReplanningEvidence.PressureEvent
  alias Orbital.ReplanningEvidence.PressureSupport

  @event_fields ~w(invalid_candidate_limit_policy invalid_candidate_limit_policy_reason
                   selection_order kept_candidate_ids dropped_candidate_ids
                   required_operator_action)
  @count_fields ~w(input_candidate_count kept_candidate_count dropped_candidate_count)

  def source(%{"source_refresh_budget_report" => %{} = source} = row)
      when map_size(source) > 0 do
    {pressure_row(source, row), "source_refresh_budget_report"}
  end

  def source(row), do: {pressure_row(row, row), "refresh_budget_review"}

  def pressure_row(source, row) do
    source
    |> Encoding.stringify_keys()
    |> PressureSupport.put_row_fallbacks(
      row,
      ["id" | @count_fields] ++ ["max_candidate_activities" | @event_fields]
    )
    |> put_if_present("source_refresh_budget_report", row["source_refresh_budget_report"])
  end

  def review_row?(row) do
    (row["source_review_type"] == "refresh_budget_review" or
       row["review_type"] == "refresh_budget_review" or
       row["import_action"] == "review_refresh_budget") and
      relaxed_limit(row) != nil
  end

  def pressure_branch(row, source_path, index),
    do: PressureEvent.branch(spec(), row, source_path, index)

  def pressure_event(row, source_path), do: PressureEvent.event(spec(), row, source_path)

  def relaxed_limit(row) do
    dropped_count = ScalarValues.ceil_count(row["dropped_candidate_count"] || 0)
    invalid_policy? = row["invalid_candidate_limit_policy"] == true

    if dropped_count > 0 or invalid_policy? do
      input_count = ScalarValues.ceil_count(row["input_candidate_count"] || 0)
      kept_count = ScalarValues.ceil_count(row["kept_candidate_count"] || 0)
      current_limit = ScalarValues.ceil_count(row["max_candidate_activities"] || 0)

      [input_count, kept_count + dropped_count, current_limit + dropped_count]
      |> Enum.reject(&(&1 <= 0))
      |> Enum.max(fn -> nil end)
      |> case do
        limit when is_integer(limit) and limit > current_limit -> limit
        limit when is_integer(limit) and invalid_policy? -> limit
        _limit -> nil
      end
    end
  end

  defp spec do
    %{
      type: "refresh_budget_pressure",
      scope: "refresh_budget",
      reason: "refresh_budget_candidate_limit_pressure",
      reviewable: &pressure?/1,
      fields: @event_fields,
      extra: &extra/1,
      key: ["id", "subject_id"],
      identity: ["id", "subject_id", "refresh_gate_status", &"limit_#{relaxed_limit(&1)}"],
      prefixes: {"derived_refresh_budget_pressure_", "Derived refresh-budget pressure "}
    }
  end

  defp pressure?(row) do
    limit = relaxed_limit(row)
    is_integer(limit) and limit > 0
  end

  defp extra(row) do
    counts = Map.new(@count_fields, &{&1, ScalarValues.ceil_count(row[&1] || 0)})

    Map.merge(counts, %{
      "current_max_candidate_activities" =>
        ScalarValues.numeric_or_nil(row["max_candidate_activities"]),
      "relaxed_max_candidate_activities" => relaxed_limit(row),
      "source_refresh_budget_report" => Map.get(row, "source_refresh_budget_report", row)
    })
  end
end
