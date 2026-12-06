defmodule Orbital.Activity.Timeline.Integrity do
  @moduledoc """
  Builds the `timeline_integrity_report.v2` artifact.
  """

  alias Orbital.Artifact.Encoding

  @integrity_report_schema_contract Orbital.Activity.Timeline.Model.integrity_report_schema_contract()

  @doc """
  Builds an artifact-only timeline integrity summary for planned activities.

  This helper exposes the same dependency and exclusivity validation evidence
  used by operational timeline reports, but returns only integrity-review rows
  and row-derived counts. It does not mutate schedules, approve work, or execute
  commands. Missing-dependency validation defaults on because callers are asking
  explicitly for integrity validation; pass `validate_missing_dependencies?: false`
  to mirror partial-list operational report behavior.
  """
  def integrity_report(activities, opts \\ [])

  @doc false
  def integrity_report(
        %{"schema_contract" => @integrity_report_schema_contract} = integrity_report,
        _opts
      ) do
    integrity_report
  end

  @doc false
  def integrity_report(
        %{schema_contract: @integrity_report_schema_contract} = integrity_report,
        opts
      ) do
    integrity_report
    |> Encoding.stringify_keys()
    |> integrity_report(opts)
  end

  @doc false
  def integrity_report(activities, opts) when is_list(activities) do
    source = opts |> Keyword.get(:source, "timeline.activities") |> to_string()
    validate_missing_dependencies? = Keyword.get(opts, :validate_missing_dependencies?, true)

    rows =
      activities
      |> Enum.with_index(1)
      |> Enum.map(&Orbital.Activity.Timeline.Rows.activity_input_to_timeline_row/1)
      |> Orbital.Activity.Timeline.Normalize.annotate_duplicate_timeline_identity_rows()
      |> Orbital.Activity.Timeline.Normalize.annotate_timeline_integrity_rows(
        validate_missing_dependencies?
      )

    review_rows =
      Enum.filter(
        rows,
        &Orbital.Activity.Timeline.Rows.integrity_review?/1
      )

    %{
      "schema_contract" => @integrity_report_schema_contract,
      "model" => "artifact_only_timeline_integrity_summary",
      "validation_level" => "artifact_contract",
      "source" => source,
      "activity_count" => length(rows),
      "valid_activity_count" => Enum.count(rows, &(&1["invalid_activity_input"] != true)),
      "invalid_activity_input_count" => Enum.count(rows, &(&1["invalid_activity_input"] == true)),
      "timeline_integrity_status" => if(review_rows == [], do: "clear", else: "review_required"),
      "timeline_integrity_review_count" => length(review_rows),
      "timeline_integrity_issue_count" => timeline_integrity_issue_count(rows),
      "timeline_integrity_issue_types" => timeline_integrity_issue_types(rows),
      "timeline_integrity_issue_type_counts" => timeline_integrity_issue_type_counts(rows),
      "required_operator_action_counts" =>
        Orbital.Activity.Timeline.Rows.count_by(
          review_rows,
          "required_operator_action"
        ),
      "operator_action_reason_counts" =>
        Orbital.Activity.Timeline.Rows.count_by(
          review_rows,
          "operator_action_reason"
        ),
      "dependency_issue_count" => dependency_issue_count(rows),
      "exclusivity_issue_count" => exclusivity_issue_count(rows),
      "review_activity_ids" =>
        timeline_row_ids(
          review_rows,
          "activity_id"
        ),
      "review_timeline_ids" =>
        timeline_row_ids(
          review_rows,
          "timeline_id"
        ),
      "review_activity_ids_by_issue_type" =>
        timeline_integrity_ids_by_issue_type(
          review_rows,
          "activity_id"
        ),
      "review_timeline_ids_by_issue_type" =>
        timeline_integrity_ids_by_issue_type(
          review_rows,
          "timeline_id"
        ),
      "review_activity_ids_by_required_operator_action" =>
        timeline_integrity_ids_by_field(
          review_rows,
          "required_operator_action",
          "activity_id"
        ),
      "review_timeline_ids_by_required_operator_action" =>
        timeline_integrity_ids_by_field(
          review_rows,
          "required_operator_action",
          "timeline_id"
        ),
      "review_activity_ids_by_operator_action_reason" =>
        timeline_integrity_ids_by_field(
          review_rows,
          "operator_action_reason",
          "activity_id"
        ),
      "review_timeline_ids_by_operator_action_reason" =>
        timeline_integrity_ids_by_field(
          review_rows,
          "operator_action_reason",
          "timeline_id"
        ),
      "dependency_review_activity_ids" =>
        timeline_integrity_scope_ids(
          review_rows,
          "dependency",
          "activity_id"
        ),
      "dependency_review_timeline_ids" =>
        timeline_integrity_scope_ids(
          review_rows,
          "dependency",
          "timeline_id"
        ),
      "exclusivity_review_activity_ids" =>
        timeline_integrity_scope_ids(
          review_rows,
          "exclusivity",
          "activity_id"
        ),
      "exclusivity_review_timeline_ids" =>
        timeline_integrity_scope_ids(
          review_rows,
          "exclusivity",
          "timeline_id"
        ),
      "invalid_activity_input_ids" =>
        timeline_integrity_scope_ids(
          review_rows,
          "invalid_activity_input",
          "activity_id"
        ),
      "missing_dependency_activity_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "missing_dependency_activity_ids"
        ),
      "missing_dependency_timeline_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "missing_dependency_timeline_ids"
        ),
      "self_dependency_activity_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "self_dependency_activity_ids"
        ),
      "self_dependency_timeline_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "self_dependency_timeline_ids"
        ),
      "duplicate_dependency_activity_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "duplicate_dependency_activity_ids"
        ),
      "duplicate_dependency_timeline_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "duplicate_dependency_timeline_ids"
        ),
      "duplicate_exclusivity_activity_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "duplicate_exclusivity_activity_ids"
        ),
      "duplicate_exclusivity_timeline_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "duplicate_exclusivity_timeline_ids"
        ),
      "dependency_cycle_activity_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "dependency_cycle_activity_ids"
        ),
      "dependency_cycle_timeline_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "dependency_cycle_timeline_ids"
        ),
      "dependency_order_violation_activity_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "dependency_order_violation_activity_ids"
        ),
      "dependency_order_violation_timeline_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "dependency_order_violation_timeline_ids"
        ),
      "exclusivity_violation_activity_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "exclusivity_violation_activity_ids"
        ),
      "exclusivity_violation_timeline_ids" =>
        timeline_integrity_row_list_ids(
          review_rows,
          "exclusivity_violation_timeline_ids"
        ),
      "rows" => review_rows,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_schedule_mutation",
        "scope" => "dependency_and_exclusivity_integrity_validation",
        "missing_dependency_validation" =>
          if(validate_missing_dependencies?, do: "enabled", else: "disabled"),
        "source" => source
      },
      "model_limits" => Orbital.Activity.Timeline.Model.model_limits()
    }
  end

  @doc false
  def integrity_report(_activities, _opts),
    do: raise(ArgumentError, "activities must be a list")

  def timeline_integrity_issue_count(rows) do
    Enum.reduce(rows, 0, &(&2 + Map.get(&1, "timeline_integrity_issue_count", 0)))
  end

  def timeline_integrity_issue_types(rows) do
    rows
    |> Enum.flat_map(
      &Orbital.Activity.Timeline.Normalize.list_value(&1, "timeline_integrity_issue_types")
    )
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp timeline_integrity_issue_type_counts(rows) do
    rows
    |> Enum.flat_map(
      &Orbital.Activity.Timeline.Normalize.list_value(&1, "timeline_integrity_issues")
    )
    |> Enum.map(&Map.get(&1, "type"))
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
    |> Orbital.Activity.Timeline.Rows.sort_count_map()
  end

  def dependency_issue_count(rows) do
    rows
    |> Enum.flat_map(
      &Orbital.Activity.Timeline.Normalize.list_value(&1, "timeline_integrity_issues")
    )
    |> Enum.count(fn issue ->
      is_map(issue) and
        issue
        |> Map.get("type")
        |> dependency_issue_type?()
    end)
  end

  def exclusivity_issue_count(rows) do
    rows
    |> Enum.flat_map(
      &Orbital.Activity.Timeline.Normalize.list_value(&1, "timeline_integrity_issues")
    )
    |> Enum.count(fn issue ->
      is_map(issue) and
        issue
        |> Map.get("type")
        |> exclusivity_issue_type?()
    end)
  end

  defp dependency_issue_type?(type) when is_binary(type), do: String.contains?(type, "dependency")
  defp dependency_issue_type?(_type), do: false

  defp exclusivity_issue_type?(type) when is_binary(type),
    do: String.contains?(type, "exclusivity")

  defp exclusivity_issue_type?(_type), do: false

  def timeline_row_ids(rows, field) do
    rows
    |> Enum.map(&Map.get(&1, field))
    |> Orbital.Activity.Timeline.Rows.sorted_uniq()
  end

  defp timeline_integrity_scope_ids(rows, issue_type_fragment, field) do
    rows
    |> Enum.filter(fn row ->
      row
      |> Orbital.Activity.Timeline.Normalize.list_value("timeline_integrity_issue_types")
      |> Enum.any?(&String.contains?(&1, issue_type_fragment))
    end)
    |> timeline_row_ids(field)
  end

  defp timeline_integrity_ids_by_issue_type(rows, id_field) do
    rows
    |> Enum.flat_map(fn row ->
      row
      |> Orbital.Activity.Timeline.Normalize.list_value("timeline_integrity_issue_types")
      |> Enum.map(&{&1, row[id_field]})
    end)
    |> grouped_sorted_ids()
  end

  defp timeline_integrity_ids_by_field(rows, group_field, id_field) do
    rows
    |> Enum.map(&{&1[group_field], &1[id_field]})
    |> grouped_sorted_ids()
  end

  defp grouped_sorted_ids(pairs) do
    pairs
    |> Enum.reject(fn {group, id} -> is_nil(group) or is_nil(id) end)
    |> Enum.group_by(fn {group, _id} -> group end, fn {_group, id} -> id end)
    |> Enum.sort_by(fn {group, _ids} -> group end)
    |> Map.new(fn {group, ids} -> {group, Orbital.Activity.Timeline.Rows.sorted_uniq(ids)} end)
  end

  def timeline_integrity_row_list_ids(rows, field) do
    rows
    |> Enum.flat_map(&Orbital.Activity.Timeline.Normalize.list_value(&1, field))
    |> Orbital.Activity.Timeline.Rows.sorted_uniq()
  end

  def timeline_diff_status_ids(rows, status) do
    rows
    |> Enum.filter(&(&1["diff_status"] == status))
    |> timeline_row_ids("timeline_id")
  end

  def issue(type, fields), do: Map.put(fields, "type", type)
end
