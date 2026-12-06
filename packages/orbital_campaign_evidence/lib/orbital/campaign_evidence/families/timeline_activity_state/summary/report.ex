defmodule Orbital.CampaignEvidence.Families.TimelineActivityState.Summary.Report do
  @moduledoc false
  # Values read from one timeline activity state or activity lifecycle state input.
  # An activity state either carries `rows` or is itself the single row; a
  # lifecycle state is always read as one row.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [sorted_string_values: 1]

  def rows(%{"rows" => rows} = state) when is_list(rows) do
    rows
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> Enum.filter(&is_map/1)
    |> case do
      [] -> [Map.delete(state, "rows")]
      row_maps -> row_maps
    end
  end

  def rows(%{} = state), do: [EncodedValue.stringify_keys(state)]
  def rows(_state), do: []

  def row_count(%{"rows" => rows}) when is_list(rows), do: length(rows)
  def row_count(%{}), do: 1
  def row_count(_state), do: 0

  def activity_ids(row) do
    [
      row["activity_id"],
      row["planned_activity_id"],
      row["realized_activity_id"],
      get_in(row, ["timeline_identity", "activity_id"]),
      get_in(row, ["source_activity_context", "activity_id"]),
      get_in(row, ["source_activity_context", "id"]),
      get_in(row, ["realized_activity_context", "activity_id"]),
      get_in(row, ["realized_activity_context", "id"])
    ] ++ List.wrap(Map.get(row, "activity_ids")) ++ List.wrap(Map.get(row, "review_activity_ids"))
  end

  def timeline_ids(row) do
    [
      row["timeline_id"],
      row["planned_timeline_id"],
      row["realized_timeline_id"],
      get_in(row, ["timeline_identity", "timeline_id"])
    ]
  end

  def invalid_activity_input_count(%{} = row) do
    case Map.get(row, "invalid_activity_input_count") do
      count when is_integer(count) and count >= 0 -> count
      count when is_float(count) and count >= 0 -> trunc(count)
      _count -> if Map.get(row, "invalid_activity_input") == true, do: 1, else: 0
    end
  end

  def invalid_activity_input_count(_row), do: 0

  def invalid_activity_input_reasons(%{} = row) do
    (List.wrap(Map.get(row, "invalid_activity_input_reasons")) ++
       List.wrap(Map.get(row, "invalid_activity_input_reason")))
    |> sorted_string_values()
  end

  def invalid_activity_input_reasons(_row), do: []

  def review_required?(%{} = row) do
    Map.get(row, "review_required") == true or
      Map.get(row, "requires_operator_review") == true
  end

  def review_required?(_row), do: false

  # A row's `required_operator_action` is looked through when it is itself a map.
  def present_action?(%{} = row), do: present_action?(Map.get(row, "required_operator_action"))
  def present_action?(action) when action in [nil, "", "none"], do: false
  def present_action?(_action), do: true

  # Lifecycle states list their actions under either field and route review
  # actions to an operator.
  def lifecycle_actions(state) do
    (List.wrap(Map.get(state, "required_operator_actions")) ++
       List.wrap(Map.get(state, "required_operator_action")))
    |> sorted_string_values()
  end

  def lifecycle_review_required?(%{} = state) do
    Map.get(state, "review_required") == true or
      Map.get(state, "requires_operator_review") == true or
      Enum.any?(
        lifecycle_actions(state),
        &(is_binary(&1) and String.starts_with?(&1, "review"))
      )
  end

  def transition_application_provenance(state) do
    [
      Map.get(state, "transition_application_provenance"),
      get_in(state, ["activity_context", "transition_application_provenance"]),
      get_in(state, ["planned_activity_context", "transition_application_provenance"]),
      get_in(state, ["realized_activity_context", "transition_application_provenance"])
    ]
    |> Enum.filter(&is_map/1)
    |> Enum.uniq()
  end
end
