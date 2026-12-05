defmodule OrbitalDynamics.OperatorReview.CommandWindow do
  @moduledoc false

  alias Orbital.Lineage.Rows
  alias OrbitalDynamics.CampaignEvidence.Families.CommandWindow.ReviewRows, as: FamilyReviewRows

  import OrbitalDynamics.OperatorReview.RowSupport,
    only: [build_package: 4, first_map: 1, matched_policy_escalation: 1, stringify_keys: 1]

  def package(report) do
    {rows, source_artifact_id, provenance} = package_input(report)

    build_package(rows, "command_window_report.v1", source_artifact_id, provenance)
  end

  def candidate_refresh_rows(artifact) do
    direct_rows =
      [
        {"candidate_refresh.source_command_window_report",
         artifact["source_command_window_report"]},
        {"candidate_refresh.command_window_report", artifact["command_window_report"]}
      ]
      |> Enum.flat_map(fn {source, report_or_reports} ->
        source_report_rows(report_or_reports, source)
      end)

    direct_rows ++ candidate_refresh_result_artifact_rows(artifact)
  end

  def package_input(report) do
    report = stringify_keys(report || %{})

    {
      rows(Map.get(report, "rows", [])),
      Map.get(report, "id") || Map.get(report, "source") || "command_window_report",
      Map.get(report, "provenance", %{})
    }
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
         %{"schema_contract" => "command_window_report.v1"} = report,
         source
       ) do
    source_report_rows(report, source)
  end

  defp result_artifact_rows(%{} = artifact, source) do
    artifact = stringify_keys(artifact)

    [
      {"#{source}.source_command_window_report", artifact["source_command_window_report"]},
      {"#{source}.command_window_report", artifact["command_window_report"]}
    ]
    |> Enum.flat_map(fn {report_source, report_or_reports} ->
      source_report_rows(report_or_reports, report_source)
    end)
  end

  defp result_artifact_rows(_artifact, _source), do: []

  def rows(rows, source \\ "command_window_report.rows") do
    rows
    |> Enum.map(&stringify_keys/1)
    |> Enum.reject(&(&1["required_operator_action"] in no_command_window_review_actions()))
    |> Enum.with_index(1)
    |> Enum.map(fn {row, index} ->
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

  defp no_command_window_review_actions do
    ["monitor_activity", "none_locked_activity", "none_terminal_activity"]
  end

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

  def normalize_provider_result_artifact_fields(%{} = map) do
    Enum.reduce(provider_result_fields(), map, fn field, acc ->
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

  defp provider_result_fields,
    do: ~w(contact_result command_result observation_result maneuver_result)

  defp provider_result_values(result) when is_binary(result) do
    result
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp provider_result_values(values) when is_list(values) do
    Enum.flat_map(values, &provider_result_values/1)
  end

  defp provider_result_values(%{} = result) do
    Enum.flat_map(provider_result_map_value_keys(), fn key ->
      result
      |> Map.get(key)
      |> provider_result_values()
    end)
  end

  defp provider_result_values(nil), do: []

  defp provider_result_values(result) when is_atom(result) do
    result
    |> Atom.to_string()
    |> provider_result_values()
  end

  defp provider_result_values(result)
       when is_integer(result) or is_float(result) or is_boolean(result) do
    result
    |> to_string()
    |> provider_result_values()
  end

  defp provider_result_values(_result), do: []

  def provider_result_artifact_value(nil), do: nil

  def provider_result_artifact_value(result) when is_binary(result) do
    case String.trim(result) do
      "" -> nil
      _value -> result
    end
  end

  def provider_result_artifact_value(results) when is_list(results) do
    case provider_result_values(results) do
      [] -> nil
      values -> Enum.join(values, ",")
    end
  end

  def provider_result_artifact_value(%{} = result) do
    case provider_result_values(result) do
      [] -> nil
      values -> Enum.join(values, ",")
    end
  end

  def provider_result_artifact_value(result) when is_integer(result),
    do: Integer.to_string(result)

  def provider_result_artifact_value(result) when is_float(result), do: Float.to_string(result)
  def provider_result_artifact_value(result) when is_boolean(result), do: Atom.to_string(result)

  def provider_result_artifact_value(result) when is_atom(result) do
    result
    |> Atom.to_string()
    |> provider_result_artifact_value()
  end

  def provider_result_artifact_value(_result), do: nil

  defp provider_result_map_value_keys do
    ~w(result results outcome outcomes status state disposition provider_result provider_results provider_outcome provider_outcomes provider_status provider_state provider_code code reason reasons message messages error errors details metadata provider diagnostics)
  end
end
