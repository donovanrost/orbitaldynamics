defmodule OrbitalDynamics.CampaignPlanner.RefreshBudgetPressureEvents do
  @moduledoc false

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  def source(%{"source_refresh_budget_report" => %{} = source} = row)
      when map_size(source) > 0 do
    {pressure_row(source, row), "source_refresh_budget_report"}
  end

  def source(row), do: {pressure_row(row, row), "refresh_budget_review"}

  def pressure_row(source, row) do
    source
    |> Encoding.stringify_keys()
    |> put_operator_review_row_fallback(row, "id", nil)
    |> put_operator_review_row_fallback(row, "input_candidate_count", nil)
    |> put_operator_review_row_fallback(row, "kept_candidate_count", nil)
    |> put_operator_review_row_fallback(row, "dropped_candidate_count", nil)
    |> put_operator_review_row_fallback(row, "max_candidate_activities", nil)
    |> put_operator_review_row_fallback(row, "invalid_candidate_limit_policy", nil)
    |> put_operator_review_row_fallback(row, "invalid_candidate_limit_policy_reason", nil)
    |> put_operator_review_row_fallback(row, "selection_order", nil)
    |> put_operator_review_row_fallback(row, "kept_candidate_ids", nil)
    |> put_operator_review_row_fallback(row, "dropped_candidate_ids", nil)
    |> put_operator_review_row_fallback(row, "required_operator_action", nil)
    |> put_if_present("source_refresh_budget_report", row["source_refresh_budget_report"])
  end

  def review_row?(row) do
    (row["source_review_type"] == "refresh_budget_review" or
       row["review_type"] == "refresh_budget_review" or
       row["import_action"] == "review_refresh_budget") and
      relaxed_limit(row) != nil
  end

  def pressure_branch(row, source_path, index) do
    case pressure_event(row, source_path) do
      nil ->
        []

      event ->
        identity = pressure_identity(row, index)

        [
          %{
            "id" => "derived_refresh_budget_pressure_#{identity}",
            "label" => "Derived refresh-budget pressure #{identity}",
            "events" => [event],
            "metadata" => %{"derived_source" => source_path}
          }
        ]
    end
  end

  def pressure_event(row, source_path) do
    case relaxed_limit(row) do
      relaxed_limit when is_integer(relaxed_limit) and relaxed_limit > 0 ->
        %{
          "type" => "refresh_budget_pressure",
          "input_candidate_count" => ScalarValues.ceil_count(row["input_candidate_count"] || 0),
          "kept_candidate_count" => ScalarValues.ceil_count(row["kept_candidate_count"] || 0),
          "dropped_candidate_count" =>
            ScalarValues.ceil_count(row["dropped_candidate_count"] || 0),
          "current_max_candidate_activities" =>
            ScalarValues.numeric_or_nil(row["max_candidate_activities"]),
          "relaxed_max_candidate_activities" => relaxed_limit,
          "invalid_candidate_limit_policy" => row["invalid_candidate_limit_policy"],
          "invalid_candidate_limit_policy_reason" => row["invalid_candidate_limit_policy_reason"],
          "selection_order" => row["selection_order"],
          "kept_candidate_ids" => row["kept_candidate_ids"],
          "dropped_candidate_ids" => row["dropped_candidate_ids"],
          "required_operator_action" => row["required_operator_action"],
          "derivation_reasons" => ["refresh_budget_candidate_limit_pressure"],
          "feedback_source" => source_path,
          "feedback_scope" => "refresh_budget",
          "feedback_key" => row["id"] || row["subject_id"] || "refresh_budget",
          "trust_boundary" => operator_review_trust_boundary(row),
          "source_refresh_budget_report" => Map.get(row, "source_refresh_budget_report", row)
        }
        |> Encoding.compact_map()

      _limit ->
        nil
    end
  end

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

  defp pressure_identity(row, index) do
    [
      row["id"],
      row["subject_id"],
      row["refresh_gate_status"],
      "limit_#{relaxed_limit(row)}",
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

  defp put_operator_review_row_fallback(source, row, field, row_field) do
    row_field = row_field || field

    case Map.get(source, field) do
      value when value in [nil, ""] -> put_if_present(source, field, row[row_field])
      _value -> source
    end
  end

  defp put_if_present(map, _key, value) when value in [nil, ""], do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)
end
