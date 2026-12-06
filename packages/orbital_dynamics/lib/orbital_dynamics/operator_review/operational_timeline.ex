defmodule OrbitalDynamics.OperatorReview.OperationalTimeline do
  @moduledoc false

  alias OrbitalDynamics.OperatorReview.CandidateRefreshWalk
  alias Orbital.Lineage.Rows

  alias OrbitalDynamics.CampaignEvidence.Families.OperationalTimeline.ReviewRows,
    as: FamilyReviewRows

  import OrbitalDynamics.OperatorReview.RowSupport,
    only: [
      build_package: 4,
      matched_policy_escalation: 1,
      provider_result_artifact_value: 1,
      review_id: 1,
      stringify_keys: 1
    ]

  @provider_result_fields ~w(contact_result command_result observation_result maneuver_result)

  def report_package(report) do
    {rows, source_artifact_id, provenance} = report_package_input(report)

    build_package(rows, "operational_timeline_report.v2", source_artifact_id, provenance)
  end

  def planned_activity_package(activity) do
    {rows, source_artifact_id, provenance} = planned_activity_package_input(activity)

    build_package(rows, "planned_activity.v2", source_artifact_id, provenance)
  end

  def report_package_input(report) do
    report = stringify_keys(report || %{})

    {
      rows(Map.get(report, "rows", [])),
      Map.get(report, "id") || Map.get(report, "source") || "operational_timeline_report",
      Map.get(report, "provenance", %{})
    }
  end

  def planned_activity_package_input(activity) do
    activity = stringify_keys(activity || %{})

    report =
      OrbitalDynamics.Timeline.operational_report([activity],
        source: "planned_activity",
        source_assumption: "standalone planned_activity.v2 row"
      )

    {
      rows(Map.get(report, "rows", []), "planned_activity"),
      Map.get(activity, "id") || Map.get(activity, "activity_id") || "planned_activity",
      Map.get(activity, "provenance", %{})
    }
  end

  @walk %{
    stringify: true,
    direct: [["source_operational_timeline_report"], ["operational_timeline_report"]],
    result_contract: "operational_timeline_report.v2",
    result_keys: [["source_operational_timeline_report"], ["operational_timeline_report"]]
  }

  def candidate_refresh_rows(artifact),
    do: CandidateRefreshWalk.rows(artifact, @walk, &source_report_rows/2)

  def source_report_rows(reports, source) when is_list(reports) do
    reports
    |> Enum.with_index()
    |> Enum.flat_map(fn {report, index} ->
      source_report_rows(report, "#{source}[#{index}]")
    end)
  end

  def source_report_rows(%{} = report, source) do
    report
    |> stringify_keys()
    |> Map.get("rows", [])
    |> rows("#{source}.rows")
  end

  def source_report_rows(_report, _source), do: []

  def strategy_rows(branches) do
    branches
    |> Enum.map(&stringify_keys/1)
    |> Enum.flat_map(fn branch ->
      branch_id = Map.get(branch, "branch_id")

      branch
      |> get_in(["repair_result", "operational_timeline_report", "rows"])
      |> List.wrap()
      |> rows("campaign_strategy.branches.repair_result.operational_timeline_report.rows")
      |> Enum.map(fn row ->
        row
        |> Map.put("branch_id", branch_id)
        |> Map.update("id", nil, &review_id(["strategy", branch_id, &1]))
      end)
    end)
  end

  defp first_map(values) when is_list(values) do
    Enum.find(values, %{}, &is_map/1)
  end

  defp first_map(_values), do: %{}

  def rows(rows, source \\ "operational_timeline_report.rows") do
    rows
    |> Enum.map(&stringify_keys/1)
    |> Enum.reject(&(&1["required_operator_action"] in no_operational_timeline_review_actions()))
    |> Enum.with_index(1)
    |> Enum.map(fn {row, index} ->
      row = sanitize_row_activity_context_scheduler_handoff(row)
      requirement = row["approval_requirements"] |> first_map() |> stringify_keys()
      rule_match = row["approval_rule_matches"] |> first_map() |> stringify_keys()
      policy_decision = stringify_keys(row["policy_decision"] || %{})
      policy_escalation = row |> matched_policy_escalation() |> stringify_keys()

      Rows.build(FamilyReviewRows.spec(), row, %{
        source: source,
        index: index,
        bound: %{
          requirement: requirement,
          rule_match: rule_match,
          policy_decision: policy_decision,
          policy_escalation: policy_escalation
        }
      })
    end)
  end

  defp no_operational_timeline_review_actions,
    do: ["monitor_activity", "none_locked_activity", "none_terminal_activity"]

  def row_or_context_value(row, field) do
    case Map.fetch(row, field) do
      {:ok, nil} -> get_in(row, ["activity_context", field])
      {:ok, value} -> value
      :error -> get_in(row, ["activity_context", field])
    end
  end

  def row_or_context_provider_result_value(row, field) do
    row
    |> row_or_context_value(field)
    |> provider_result_artifact_value()
  end

  def normalize_provider_result_artifact_fields(%{} = map) do
    Enum.reduce(@provider_result_fields, map, fn field, acc ->
      case Map.fetch(acc, field) do
        {:ok, value} ->
          case provider_result_artifact_value(value) do
            nil -> Map.delete(acc, field)
            normalized -> Map.put(acc, field, normalized)
          end

        :error ->
          acc
      end
    end)
  end

  def normalize_provider_result_artifact_fields(value), do: value

  def row_or_scheduler_handoff_value(row, field, scheduler_handoff_path) do
    case Map.fetch(row, field) do
      {:ok, value} ->
        value

      :error ->
        path = List.wrap(scheduler_handoff_path)

        case row_activity_context_scheduler_handoff(row) do
          %{} = scheduler_handoff -> get_in(scheduler_handoff, path)
          _scheduler_handoff -> nil
        end
    end
  end

  defp sanitize_row_activity_context_scheduler_handoff(
         %{"activity_context" => %{"scheduler_handoff" => scheduler_handoff} = context} = row
       )
       when not is_map(scheduler_handoff) do
    source_scheduler_handoff = %{"invalid_import_shape" => stringify_keys(scheduler_handoff)}

    sanitized_context =
      context
      |> Map.delete("scheduler_handoff")
      |> Map.put("invalid_scheduler_handoff", true)
      |> Map.put("invalid_scheduler_handoff_reason", "scheduler_handoff_must_be_object")
      |> Map.put("source_scheduler_handoff", source_scheduler_handoff)

    row
    |> Map.put("activity_context", sanitized_context)
    |> Map.put("scheduler_handoff_status", row["scheduler_handoff_status"] || "invalid")
    |> Map.put("invalid_scheduler_handoff", true)
    |> Map.put("invalid_scheduler_handoff_reason", "scheduler_handoff_must_be_object")
    |> Map.put("source_scheduler_handoff", source_scheduler_handoff)
  end

  defp sanitize_row_activity_context_scheduler_handoff(row), do: row

  defp row_activity_context_scheduler_handoff(%{"activity_context" => %{} = context}),
    do: Map.get(context, "scheduler_handoff")

  defp row_activity_context_scheduler_handoff(_row), do: nil

  def operational_timeline_approval_status(%{"required_operator_action" => action})
      when action in [
             "review_command_contact",
             "review_activity_approval",
             "resolve_rejected_activity",
             "resolve_contact_conflict",
             "review_terminal_activity_exception"
           ],
      do: "operator_review_required"

  def operational_timeline_approval_status(row),
    do: Map.get(row, "approval_status", "operator_review_required")
end
