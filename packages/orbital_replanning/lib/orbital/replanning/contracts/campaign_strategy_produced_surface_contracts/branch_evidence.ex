defmodule Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.BranchEvidence do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` for the branch comparison score, operational, risk classification and resource impact evidence.
  """

  import Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.Support

  @branch_comparison_resource_impact_fields [
    {"fuel_margin", "fuel_margin"},
    {"power_margin", "power_margin"},
    {"storage_margin", "storage_margin"},
    {"downlink_capacity_margin", "downlink_capacity_margin"},
    {"thermal_margin_c", "thermal_margin_c"},
    {"spacecraft_availability", "spacecraft_availability"},
    {"payload_availability", "payload_availability"},
    {"antenna_availability", "antenna_availability"},
    {"resource_score_adjustment", "score_adjustment"},
    {"fuel_preservation_mode", "fuel_preservation_mode"}
  ]

  def validate(issues, artifact) do
    issues
    |> validate_branch_comparison_score_evidence(artifact)
    |> validate_branch_comparison_operational_evidence(artifact)
    |> validate_branch_comparison_risk_classifications(artifact)
    |> validate_branch_comparison_resource_impacts(artifact)
  end

  defp validate_branch_comparison_score_evidence(
         issues,
         %{
           "branches" => branches,
           "branch_comparison_report" => %{"rows" => rows}
         }
       )
       when is_list(branches) and is_list(rows) do
    if Enum.all?(branches, &branch_id_input?/1) and Enum.all?(rows, &branch_id_input?/1) and
         Enum.map(rows, &Map.fetch!(&1, "branch_id")) ==
           Enum.map(branches, &Map.fetch!(&1, "branch_id")) do
      branches
      |> Enum.zip(rows)
      |> Enum.with_index()
      |> Enum.reduce(issues, fn {{branch, row}, index}, acc ->
        validate_branch_comparison_score_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_score_evidence(issues, _artifact), do: issues

  defp validate_branch_comparison_score_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"

    score_terms =
      case Map.get(branch, "score_terms") do
        %{} = terms -> terms
        _terms -> %{}
      end

    issues
    |> validate_optional_copy(
      path <> ".score",
      row,
      "score",
      Map.get(branch, "score"),
      "must match the enclosing branch score"
    )
    |> validate_optional_copy(
      path <> ".raw_score",
      row,
      "raw_score",
      Map.get(score_terms, "raw_score"),
      "must match the enclosing branch score_terms.raw_score"
    )
    |> validate_optional_copy(
      path <> ".branch_probability",
      row,
      "branch_probability",
      Map.get(branch, "probability"),
      "must match the enclosing branch probability"
    )
    |> validate_optional_copy(
      path <> ".expected_score",
      row,
      "expected_score",
      Map.get(score_terms, "expected_score", Map.get(branch, "score")),
      "must match the enclosing branch expected score"
    )
    |> validate_optional_copy(
      path <> ".score_terms",
      row,
      "score_terms",
      score_terms,
      "must match the enclosing branch score_terms"
    )
  end

  defp validate_branch_comparison_operational_evidence(
         issues,
         %{
           "branches" => branches,
           "branch_comparison_report" => %{"rows" => rows}
         }
       )
       when is_list(branches) and is_list(rows) do
    if Enum.all?(branches, &branch_id_input?/1) and Enum.all?(rows, &branch_id_input?/1) and
         Enum.map(rows, &Map.fetch!(&1, "branch_id")) ==
           Enum.map(branches, &Map.fetch!(&1, "branch_id")) do
      branches
      |> Enum.zip(rows)
      |> Enum.with_index()
      |> Enum.reduce(issues, fn {{branch, row}, index}, acc ->
        validate_branch_comparison_operational_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_operational_evidence(issues, _artifact), do: issues

  defp validate_branch_comparison_operational_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"

    issues
    |> validate_optional_copy(
      path <> ".approval_status",
      row,
      "approval_status",
      Map.get(branch, "approval_status"),
      "must match the enclosing branch approval_status"
    )
    |> validate_optional_copy(
      path <> ".risk_count",
      row,
      "risk_count",
      list_length(Map.get(branch, "risk_indicators")),
      "must match the enclosing branch risk_indicators count"
    )
    |> validate_optional_copy(
      path <> ".approval_requirement_count",
      row,
      "approval_requirement_count",
      list_length(Map.get(branch, "approval_requirements")),
      "must match the enclosing branch approval_requirements count"
    )
    |> validate_optional_copy(
      path <> ".candidate_activity_count",
      row,
      "candidate_activity_count",
      nested_list_length(Map.get(branch, "candidate_plan"), "strategic_additions"),
      "must match the enclosing branch strategic_additions count"
    )
    |> validate_optional_copy(
      path <> ".repair_delta_count",
      row,
      "repair_delta_count",
      nested_list_length(Map.get(branch, "repair_result"), "deltas"),
      "must match the enclosing branch repair deltas count"
    )
  end

  defp nested_list_length(%{} = container, field),
    do: container |> Map.get(field, []) |> list_length()

  defp nested_list_length(_container, _field), do: nil

  defp validate_branch_comparison_risk_classifications(
         issues,
         %{
           "branches" => branches,
           "branch_comparison_report" => %{"rows" => rows}
         }
       )
       when is_list(branches) and is_list(rows) do
    if Enum.all?(branches, &branch_id_input?/1) and Enum.all?(rows, &branch_id_input?/1) and
         Enum.map(rows, &Map.fetch!(&1, "branch_id")) ==
           Enum.map(branches, &Map.fetch!(&1, "branch_id")) do
      branches
      |> Enum.zip(rows)
      |> Enum.with_index()
      |> Enum.reduce(issues, fn {{branch, row}, index}, acc ->
        validate_branch_comparison_risk_classification_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_risk_classifications(issues, _artifact), do: issues

  defp validate_branch_comparison_risk_classification_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"
    risk_indicators = Map.get(branch, "risk_indicators", [])
    feedback_adjustments = map_value(branch, "feedback_adjustments")
    resource_impacts = map_value(branch, "resource_impacts")

    issues
    |> validate_optional_copy(
      path <> ".risk_types",
      row,
      "risk_types",
      branch_risk_types(risk_indicators),
      "must match the enclosing branch risk indicator types"
    )
    |> validate_optional_copy(
      path <> ".high_risk_types",
      row,
      "high_risk_types",
      branch_risk_types(risk_indicators, "high"),
      "must match the enclosing branch high-severity risk indicator types"
    )
    |> validate_optional_copy(
      path <> ".feedback_risk_types",
      row,
      "feedback_risk_types",
      feedback_adjustments |> Map.get("risk_indicators", []) |> risk_type_values(),
      "must match the enclosing branch feedback risk indicator types"
    )
    |> validate_optional_copy(
      path <> ".resource_risk_types",
      row,
      "resource_risk_types",
      resource_impacts
      |> Map.get("risk_indicators", [])
      |> risk_type_values()
      |> Enum.sort(),
      "must match the enclosing branch resource risk indicator types"
    )
  end

  defp branch_risk_types(risk_indicators, severity \\ nil) do
    risk_indicators
    |> list_maps()
    |> Enum.filter(fn risk -> is_nil(severity) or Map.get(risk, "severity") == severity end)
    |> risk_type_values()
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp risk_type_values(risk_indicators) do
    risk_indicators
    |> list_maps()
    |> Enum.map(&Map.get(&1, "type"))
    |> Enum.reject(&is_nil/1)
  end

  defp validate_branch_comparison_resource_impacts(
         issues,
         %{
           "branches" => branches,
           "branch_comparison_report" => %{"rows" => rows}
         }
       )
       when is_list(branches) and is_list(rows) do
    if Enum.all?(branches, &branch_id_input?/1) and Enum.all?(rows, &branch_id_input?/1) and
         Enum.map(rows, &Map.fetch!(&1, "branch_id")) ==
           Enum.map(branches, &Map.fetch!(&1, "branch_id")) do
      branches
      |> Enum.zip(rows)
      |> Enum.with_index()
      |> Enum.reduce(issues, fn {{branch, row}, index}, acc ->
        validate_branch_comparison_resource_impact_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_resource_impacts(issues, _artifact), do: issues

  defp validate_branch_comparison_resource_impact_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"
    resource_impacts = map_value(branch, "resource_impacts")

    Enum.reduce(
      @branch_comparison_resource_impact_fields,
      issues,
      fn {row_field, source_field}, acc ->
        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          Map.get(resource_impacts, source_field),
          "must match the enclosing branch resource_impacts.#{source_field}"
        )
      end
    )
  end
end
