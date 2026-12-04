defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineTransitionApplication.Summary do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  # Integer counts copied under their own names, except "application_count", which
  # is reported as "source_application_count".
  @count_fields ~w(
    application_count selected_activity_count selected_timeline_integrity_review_count
    selected_timeline_integrity_issue_count review_required_count preserved_source_count
    recorded_replacement_count withheld_review_count duplicate_timeline_identity_count
    duplicate_source_timeline_identity_count duplicate_replacement_timeline_identity_count
  )

  # Count maps copied as-is, defaulting to `%{}`.
  @map_fields ~w(
    selected_timeline_integrity_issue_type_counts selected_activity_id_counts
    review_activity_id_counts application_status_counts transition_decision_counts
    required_operator_action_counts duplicate_timeline_identity_scope_counts
  )

  def summary(transition_summary, summary_source, replay_scope) do
    counts = Map.new(@count_fields, &{&1, summary_integer(transition_summary, &1)})
    fields = Map.new(@map_fields, &{&1, Map.get(transition_summary, &1, %{})})
    {application_count, copied_counts} = Map.pop!(counts, "application_count")

    %{
      "model" => "artifact_only_candidate_refresh_timeline_transition_application_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(
          transition_summary,
          "timeline_transition_application_report.v1"
        ),
      "source_report_count" => summary_integer(transition_summary, "count"),
      "source_report_row_count" => source_row_count(transition_summary),
      "source_application_count" => application_count,
      "source_report_paths" => Map.get(transition_summary, "paths", []),
      "trust_boundary_status" => Map.get(transition_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(transition_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_timeline_transition_application_replay_summary",
        "timeline_application" => "not_performed_by_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_transition_application_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(copied_counts)
    |> Map.merge(pressure(fields, counts))
    |> Map.merge(fields)
    |> compact_map()
  end

  defp pressure(fields, counts) do
    count = &Map.fetch!(counts, &1)
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)

    review_action_count =
      fields |> Map.fetch!("required_operator_action_counts") |> Map.delete("none") |> map_size()

    selected_activity =
      count.("selected_activity_count") > 0 or present?.("selected_activity_id_counts")

    selected_integrity =
      count.("selected_timeline_integrity_review_count") +
        count.("selected_timeline_integrity_issue_count") > 0 or
        present?.("selected_timeline_integrity_issue_type_counts")

    review_required =
      count.("review_required_count") + count.("withheld_review_count") > 0 or
        review_action_count > 0 or present?.("review_activity_id_counts") or selected_integrity

    preserved_transition =
      count.("preserved_source_count") + count.("recorded_replacement_count") > 0

    duplicate_identity =
      count.("duplicate_timeline_identity_count") +
        count.("duplicate_source_timeline_identity_count") +
        count.("duplicate_replacement_timeline_identity_count") > 0 or
        present?.("duplicate_timeline_identity_scope_counts")

    application_evidence =
      count.("application_count") > 0 or present?.("application_status_counts") or
        present?.("transition_decision_counts")

    %{
      "branch_local_timeline_transition_application_pressure" =>
        application_evidence or selected_activity or review_required or preserved_transition or
          duplicate_identity,
      "branch_local_selected_activity_pressure" => selected_activity,
      "branch_local_selected_integrity_pressure" => selected_integrity,
      "branch_local_review_required_pressure" => review_required,
      "branch_local_preserved_transition_pressure" => preserved_transition,
      "branch_local_duplicate_identity_pressure" => duplicate_identity,
      "branch_local_operator_review_pressure" => review_action_count > 0
    }
  end

  defp source_row_count(report) do
    cond do
      summary_source?(report) ->
        first_numeric_report_count(report, [
          "source_report_row_count",
          "row_count",
          "application_count"
        ])

      true ->
        case Map.get(report, "applications", []) do
          rows when is_list(rows) and rows != [] -> length(rows)
          _rows -> first_numeric_report_count(report, ["row_count", "application_count"])
        end
    end
  end

  defp first_numeric_report_count(report, fields) do
    Enum.find_value(fields, 0, fn field ->
      case ValueEncoding.numeric_value(Map.get(report, field)) do
        value when is_number(value) and value > 0 -> ceil(value)
        value when is_number(value) -> 0
        _value -> nil
      end
    end)
  end

  defp summary_source?(%{} = report) do
    (Map.get(report, "source_summary_schema_contract") || Map.get(report, "schema_contract")) ==
      "timeline_transition_application_summary.v1"
  end

  defp summary_source?(_report), do: false

  defp source_report_summary_contract(summary, default_contract) when map_size(summary) > 0 do
    case Map.get(summary, "contract", default_contract) do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp source_report_summary_contract(_summary, _default_contract), do: nil

  defp summary_integer(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _parse -> 0
        end

      _value ->
        0
    end
  end

  defp summary_integer(_summary, _field), do: 0

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
