defmodule Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.FeedbackEvidence do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` for the branch comparison feedback, priority commitment, downlink completion, coverage and revisit and collection latency evidence.
  """

  import Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.Support

  @branch_comparison_feedback_fields [
    {"feedback_score_adjustment", "score_adjustment"},
    {"contact_success_factor", "contact_success_factor"},
    {"contact_success_factor_source", "contact_success_factor_source"},
    {"contact_success_factor_activity_source", "contact_success_factor_activity_source"},
    {"observation_success_factor", "observation_success_factor"},
    {"observation_success_factor_source", "observation_success_factor_source"},
    {"observation_success_factor_activity_source", "observation_success_factor_activity_source"},
    {"image_quality_score", "image_quality_score"},
    {"image_quality_score_source", "image_quality_score_source"},
    {"image_quality_statuses", "image_quality_statuses"},
    {"image_quality_sources", "image_quality_sources"},
    {"cloud_cover_fraction", "cloud_cover_fraction"},
    {"cloud_cover_fraction_source", "cloud_cover_fraction_source"},
    {"blur_score", "blur_score"},
    {"blur_score_source", "blur_score_source"},
    {"maneuver_success_factor", "maneuver_success_factor"},
    {"maneuver_success_factor_source", "maneuver_success_factor_source"},
    {"command_success_factor", "command_success_factor"},
    {"command_success_factor_source", "command_success_factor_source"},
    {"station_throughput_factor", "station_throughput_factor"},
    {"station_throughput_factor_source", "station_throughput_factor_source"},
    {"station_throughput_factor_activity_source", "station_throughput_factor_activity_source"},
    {"feedback_weight_sources", "feedback_weight_sources"}
  ]
  @branch_comparison_priority_target_fields [
    {"required", "required_target_ids"},
    {"satisfied", "satisfied_target_ids"},
    {"missed", "missed_target_ids"}
  ]
  @branch_comparison_priority_scalar_fields [
    {"priority_commitment_required_observation_count", "required_observation_count"},
    {"priority_commitment_planned_observation_count", "planned_observation_count"},
    {"priority_commitment_missing_observation_count", "missing_observation_count"},
    {"priority_commitment_ratio", "ratio"}
  ]
  @branch_comparison_downlink_fields [
    {"downlink_completion_required_contacts", "required_contacts"},
    {"downlink_completion_planned_contacts", "planned_contacts"},
    {"downlink_completion_required_downlink_mb", "required_downlink_mb"},
    {"downlink_completion_planned_downlink_mb", "planned_downlink_mb"},
    {"downlink_completion_ratio", "ratio"}
  ]
  @branch_comparison_coverage_revisit_fields [
    {"coverage_observed_target_count", "coverage", "observed_target_count"},
    {"revisit_count", "revisit", "revisit_count"}
  ]
  @branch_comparison_collection_latency_fields [
    {"collection_latency_ratio", "ratio"},
    {"collection_latency_objective_count", "objective_count"},
    {"collection_latency_observation_count", "observation_count"},
    {"collection_latency_satisfied_observation_count", "satisfied_observation_count"},
    {"collection_latency_unsatisfied_observation_count", "unsatisfied_observation_count"}
  ]

  def validate(issues, artifact) do
    issues
    |> validate_branch_comparison_feedback_evidence(artifact)
    |> validate_branch_comparison_priority_commitments(artifact)
    |> validate_branch_comparison_downlink_completion(artifact)
    |> validate_branch_comparison_coverage_and_revisit(artifact)
    |> validate_branch_comparison_collection_latency(artifact)
  end

  defp validate_branch_comparison_feedback_evidence(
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
        validate_branch_comparison_feedback_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_feedback_evidence(issues, _artifact), do: issues

  defp validate_branch_comparison_feedback_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"
    feedback_adjustments = map_value(branch, "feedback_adjustments")

    Enum.reduce(@branch_comparison_feedback_fields, issues, fn {row_field, source_field}, acc ->
      validate_optional_copy(
        acc,
        path <> ".#{row_field}",
        row,
        row_field,
        Map.get(feedback_adjustments, source_field),
        "must match the enclosing branch feedback_adjustments.#{source_field}"
      )
    end)
  end

  defp validate_branch_comparison_priority_commitments(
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
        validate_branch_comparison_priority_commitment_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_priority_commitments(issues, _artifact), do: issues

  defp validate_branch_comparison_priority_commitment_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"

    priority_commitments =
      branch
      |> map_value("objective_satisfaction")
      |> map_value("priority_commitments")

    issues =
      Enum.reduce(
        @branch_comparison_priority_target_fields,
        issues,
        fn {kind, source_field}, acc ->
          target_ids = list_value(priority_commitments, source_field)
          count_field = "priority_commitment_#{kind}_target_count"
          ids_field = "priority_commitment_#{kind}_target_ids"

          acc
          |> validate_optional_copy(
            path <> ".#{count_field}",
            row,
            count_field,
            length(target_ids),
            "must match the enclosing branch #{source_field} count"
          )
          |> validate_optional_copy(
            path <> ".#{ids_field}",
            row,
            ids_field,
            target_ids,
            "must match the enclosing branch objective priority #{source_field}"
          )
        end
      )

    Enum.reduce(
      @branch_comparison_priority_scalar_fields,
      issues,
      fn {row_field, source_field}, acc ->
        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          Map.get(priority_commitments, source_field),
          "must match the enclosing branch objective priority #{source_field}"
        )
      end
    )
  end

  defp list_value(%{} = container, field) do
    case Map.get(container, field, []) do
      values when is_list(values) -> values
      _values -> []
    end
  end

  defp validate_branch_comparison_downlink_completion(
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
        validate_branch_comparison_downlink_completion_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_downlink_completion(issues, _artifact), do: issues

  defp validate_branch_comparison_downlink_completion_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"

    downlink_completion =
      branch
      |> map_value("objective_satisfaction")
      |> map_value("downlink_completion")

    Enum.reduce(@branch_comparison_downlink_fields, issues, fn {row_field, source_field}, acc ->
      validate_optional_copy(
        acc,
        path <> ".#{row_field}",
        row,
        row_field,
        Map.get(downlink_completion, source_field),
        "must match the enclosing branch objective downlink_completion.#{source_field}"
      )
    end)
  end

  defp validate_branch_comparison_coverage_and_revisit(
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
        validate_branch_comparison_coverage_and_revisit_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_coverage_and_revisit(issues, _artifact), do: issues

  defp validate_branch_comparison_coverage_and_revisit_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"
    objective_satisfaction = map_value(branch, "objective_satisfaction")

    Enum.reduce(
      @branch_comparison_coverage_revisit_fields,
      issues,
      fn {row_field, group, source_field}, acc ->
        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          objective_satisfaction |> map_value(group) |> Map.get(source_field),
          "must match the enclosing branch objective #{group}.#{source_field}"
        )
      end
    )
  end

  defp validate_branch_comparison_collection_latency(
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
        validate_branch_comparison_collection_latency_row(acc, branch, row, index)
      end)
    else
      issues
    end
  end

  defp validate_branch_comparison_collection_latency(issues, _artifact), do: issues

  defp validate_branch_comparison_collection_latency_row(issues, branch, row, index) do
    path = "$.branch_comparison_report.rows[#{index}]"

    collection_latency =
      branch
      |> map_value("objective_satisfaction")
      |> map_value("collection_latency")

    Enum.reduce(
      @branch_comparison_collection_latency_fields,
      issues,
      fn {row_field, source_field}, acc ->
        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          Map.get(collection_latency, source_field),
          "must match the enclosing branch objective collection_latency.#{source_field}"
        )
      end
    )
  end
end
