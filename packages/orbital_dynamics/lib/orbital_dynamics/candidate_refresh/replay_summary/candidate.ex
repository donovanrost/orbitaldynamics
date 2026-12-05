defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.Candidate do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary

  @diff_count_fields ~w(retained_candidate_count new_candidate_count invalidated_candidate_count)

  @diff_map_fields ~w(
    diff_reason_counts invalidated_reason_counts semantic_change_reason_counts
    candidate_diff_changed_field_counts candidate_diff_candidate_id_counts
    candidate_diff_ground_station_counts
  )

  @rejection_count_fields ~w(rejected_count reviewable_count invalid_candidate_input_count)

  @rejection_map_fields ~w(
    rejection_reason_counts required_operator_action_counts
    candidate_rejection_candidate_id_counts candidate_rejection_ground_station_counts
  )

  def diff(refresh_or_artifact) do
    replay(refresh_or_artifact, "candidate_diff_report", "candidate_diff", &diff/3)
  end

  def diff(diff_summary, summary_source, replay_scope) do
    fields = fields(diff_summary, @diff_count_fields, @diff_map_fields)
    count = &Map.fetch!(fields, &1)
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)
    reason_count = &summary_integer(Map.fetch!(fields, "diff_reason_counts"), &1)

    pressure = %{
      "branch_local_diff_pressure" =>
        count.("new_candidate_count") + count.("invalidated_candidate_count") > 0 or
          Enum.any?(@diff_map_fields, present?),
      "branch_local_new_candidate_pressure" =>
        count.("new_candidate_count") > 0 or
          reason_count.("not_present_in_prior_candidate_set") > 0,
      "branch_local_invalidated_candidate_pressure" =>
        count.("invalidated_candidate_count") > 0 or present?.("invalidated_reason_counts"),
      "branch_local_semantic_change_pressure" =>
        present?.("semantic_change_reason_counts") or
          present?.("candidate_diff_changed_field_counts") or
          reason_count.("present_in_prior_candidate_set_with_semantic_changes") > 0
    }

    summary("candidate_diff", diff_summary, summary_source, replay_scope, %{})
    |> Map.merge(fields)
    |> Map.merge(pressure)
    |> compact_map()
  end

  def rejection(refresh_or_artifact) do
    replay(refresh_or_artifact, "candidate_rejection_report", "candidate_rejection", &rejection/3)
  end

  def rejection(rejection_summary, summary_source, replay_scope) do
    fields = fields(rejection_summary, @rejection_count_fields, @rejection_map_fields)
    count = &Map.fetch!(fields, &1)
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)

    pressure = %{
      "branch_local_rejection_pressure" =>
        @rejection_count_fields |> Enum.map(count) |> Enum.sum() > 0 or
          Enum.any?(@rejection_map_fields, present?),
      "branch_local_review_pressure" =>
        count.("reviewable_count") > 0 or present?.("required_operator_action_counts"),
      "branch_local_invalid_input_pressure" =>
        count.("invalid_candidate_input_count") > 0 or
          summary_integer(
            Map.fetch!(fields, "rejection_reason_counts"),
            "invalid_candidate_input"
          ) > 0
    }

    summary("candidate_rejection", rejection_summary, summary_source, replay_scope, %{
      "import_approval" => "not_granted_by_candidate_rejection_replay_summary"
    })
    |> Map.merge(fields)
    |> Map.merge(pressure)
    |> compact_map()
  end

  defp replay(refresh_or_artifact, family, name, summary) do
    branch_summary =
      SourceReportSummary.branch_family(
        refresh_or_artifact,
        family,
        &OrbitalDynamics.CampaignEvidence.Families.Summary.input_provenance/1
      )

    report_summary =
      branch_summary ||
        refresh_or_artifact
        |> SourceReportSummary.build()
        |> get_in(["source_reports", family]) ||
        %{}

    if branch_summary do
      summary.(
        report_summary,
        "candidate_refresh.candidate_source.candidate_refresh_request_source_report_summary." <>
          family,
        name <> "_candidate_source_report_summary_only"
      )
    else
      summary.(
        report_summary,
        "candidate_refresh.source_report_provenance." <> family,
        name <> "_source_report_provenance_only"
      )
    end
  end

  defp fields(report_summary, count_fields, map_fields) do
    Map.merge(
      Map.new(count_fields, &{&1, summary_integer(report_summary, &1)}),
      Map.new(map_fields, &{&1, Map.get(report_summary, &1, %{})})
    )
  end

  defp summary(name, report_summary, summary_source, replay_scope, assumptions) do
    %{
      "model" => "artifact_only_candidate_refresh_#{name}_replay_summary",
      "source" => summary_source,
      "contract" => source_report_summary_contract(report_summary, "#{name}_report.v1"),
      "source_report_count" => summary_integer(report_summary, "count"),
      "source_report_row_count" => summary_integer(report_summary, "row_count"),
      "source_report_paths" => Map.get(report_summary, "paths", []),
      "trust_boundary_status" => Map.get(report_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(report_summary, "trust_boundaries", []),
      "assumptions" =>
        Map.merge(
          %{
            "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
            "replay_scope" => replay_scope,
            "operator_authority" => "not_granted_by_#{name}_replay_summary",
            "candidate_selection" => "not_performed_by_summary",
            "cadence_write" => "not_performed_by_summary",
            "candidate_generation" => "not_performed_by_summary"
          },
          assumptions
        )
    }
  end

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
