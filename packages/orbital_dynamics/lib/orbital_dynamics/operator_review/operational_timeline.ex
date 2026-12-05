defmodule OrbitalDynamics.OperatorReview.OperationalTimeline do
  @moduledoc false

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

    build_package(rows, "operational_timeline_report.v1", source_artifact_id, provenance)
  end

  def planned_activity_package(activity) do
    {rows, source_artifact_id, provenance} = planned_activity_package_input(activity)

    build_package(rows, "planned_activity.v1", source_artifact_id, provenance)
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
        source_assumption: "standalone planned_activity.v1 row"
      )

    {
      rows(Map.get(report, "rows", []), "planned_activity"),
      Map.get(activity, "id") || Map.get(activity, "activity_id") || "planned_activity",
      Map.get(activity, "provenance", %{})
    }
  end

  def candidate_refresh_rows(artifact) do
    artifact = stringify_keys(artifact)

    direct_rows =
      [
        {"candidate_refresh.source_operational_timeline_report",
         artifact["source_operational_timeline_report"]},
        {"candidate_refresh.operational_timeline_report", artifact["operational_timeline_report"]}
      ]
      |> Enum.flat_map(fn {source, report_or_reports} ->
        source_report_rows(report_or_reports, source)
      end)

    direct_rows ++ candidate_refresh_result_artifact_rows(artifact)
  end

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

  defp candidate_refresh_result_artifact_rows(artifact) do
    [
      {"candidate_refresh.source_result_artifact", artifact["source_result_artifact"]},
      {"candidate_refresh.result_artifact", artifact["result_artifact"]}
    ]
    |> Enum.flat_map(fn {source, artifact_or_artifacts} ->
      result_artifact_rows(artifact_or_artifacts, source)
    end)
  end

  defp result_artifact_rows(artifacts, source) when is_list(artifacts) do
    artifacts
    |> Enum.with_index()
    |> Enum.flat_map(fn {artifact, index} ->
      result_artifact_rows(artifact, "#{source}[#{index}]")
    end)
  end

  defp result_artifact_rows(
         %{"schema_contract" => "operational_timeline_report.v1"} = report,
         source
       ) do
    source_report_rows(report, source)
  end

  defp result_artifact_rows(%{} = artifact, source) do
    artifact = stringify_keys(artifact)

    [
      {"#{source}.source_operational_timeline_report",
       artifact["source_operational_timeline_report"]},
      {"#{source}.operational_timeline_report", artifact["operational_timeline_report"]}
    ]
    |> Enum.flat_map(fn {report_source, report_or_reports} ->
      source_report_rows(report_or_reports, report_source)
    end)
  end

  defp result_artifact_rows(_artifact, _source), do: []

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
      row = sanitize_row_activity_context_cadence_import(row)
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

  def row_or_cadence_import_value(row, field, cadence_import_path) do
    case Map.fetch(row, field) do
      {:ok, value} ->
        value

      :error ->
        path = List.wrap(cadence_import_path)

        case row_activity_context_cadence_import(row) do
          %{} = cadence_import -> get_in(cadence_import, path)
          _cadence_import -> nil
        end
    end
  end

  defp sanitize_row_activity_context_cadence_import(
         %{"activity_context" => %{"cadence_import" => cadence_import} = context} = row
       )
       when not is_map(cadence_import) do
    source_cadence_import = %{"invalid_import_shape" => stringify_keys(cadence_import)}

    sanitized_context =
      context
      |> Map.delete("cadence_import")
      |> Map.put("invalid_cadence_import", true)
      |> Map.put("invalid_cadence_import_reason", "cadence_import_must_be_object")
      |> Map.put("source_cadence_import", source_cadence_import)

    row
    |> Map.put("activity_context", sanitized_context)
    |> Map.put("cadence_import_status", row["cadence_import_status"] || "invalid")
    |> Map.put("invalid_cadence_import", true)
    |> Map.put("invalid_cadence_import_reason", "cadence_import_must_be_object")
    |> Map.put("source_cadence_import", source_cadence_import)
  end

  defp sanitize_row_activity_context_cadence_import(row), do: row

  defp row_activity_context_cadence_import(%{"activity_context" => %{} = context}),
    do: Map.get(context, "cadence_import")

  defp row_activity_context_cadence_import(_row), do: nil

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
