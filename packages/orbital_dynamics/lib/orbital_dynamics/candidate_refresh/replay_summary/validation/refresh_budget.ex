defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.Validation.RefreshBudget do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.Validation.Common

  @name "refresh_budget"

  @pressure_fields ~w(
    branch_local_budget_pressure branch_local_dropped_candidate_pressure
    branch_local_invalid_limit_pressure branch_local_candidate_limit_applied
  )

  @count_fields ~w(
    input_candidate_count kept_candidate_count dropped_candidate_count
    invalid_candidate_limit_policy_count
  )

  @id_fields ~w(kept_candidate_ids dropped_candidate_ids)

  @source_report_fields Enum.map(@count_fields, &{&1, :count, &1}) ++
                          [
                            {"invalid_candidate_limit_policy_reason_counts", :merge_count_maps,
                             "invalid_candidate_limit_policy_reason_counts"}
                          ] ++ Enum.map(@id_fields, &{&1, :merge_string_lists, &1})

  def from_refresh(refresh_or_artifact),
    do: Common.replay(refresh_or_artifact, @name, &summary/3)

  def source_report_fields(refresh_or_artifact, source_reports) do
    Common.source_report_fields(
      refresh_or_artifact,
      source_reports,
      @name,
      &summary/3,
      @pressure_fields,
      @source_report_fields
    )
  end

  def summary(budget_summary, summary_source, replay_scope) do
    count = Map.new(@count_fields, &{&1, Common.summary_integer(budget_summary, &1)})
    ids = Map.new(@id_fields, &{&1, candidate_ids(Map.get(budget_summary, &1, []))})

    reason_counts =
      Map.get(budget_summary, "invalid_candidate_limit_policy_reason_counts", %{})

    dropped_candidate_pressure =
      count["dropped_candidate_count"] > 0 or ids["dropped_candidate_ids"] != []

    invalid_limit_pressure =
      count["invalid_candidate_limit_policy_count"] > 0 or map_size(reason_counts) > 0

    candidate_limit_applied =
      dropped_candidate_pressure or
        (count["input_candidate_count"] > 0 and
           count["kept_candidate_count"] < count["input_candidate_count"])

    Common.summary(
      @name,
      budget_summary,
      summary_source,
      replay_scope,
      count
      |> Map.merge(ids)
      |> Map.merge(%{
        "invalid_candidate_limit_policy_reason_counts" => reason_counts,
        "branch_local_budget_pressure" =>
          dropped_candidate_pressure or invalid_limit_pressure or candidate_limit_applied,
        "branch_local_dropped_candidate_pressure" => dropped_candidate_pressure,
        "branch_local_invalid_limit_pressure" => invalid_limit_pressure,
        "branch_local_candidate_limit_applied" => candidate_limit_applied
      })
    )
  end

  defp candidate_ids(%{} = candidate_ids) when map_size(candidate_ids) == 0, do: []
  defp candidate_ids(candidate_ids), do: candidate_ids
end
