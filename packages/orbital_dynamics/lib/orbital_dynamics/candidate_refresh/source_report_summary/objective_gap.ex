defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ObjectiveGap do
  @moduledoc false
  # Summarizes the objective satisfaction, objective tradeoff and score term report
  # inputs of a candidate refresh: their rows, the objective gaps they record and
  # the stations, targets, collections and activities those rows name.

  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.ObjectiveSatisfaction
  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.ObjectiveTradeoff
  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.ScoreTerm
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Counts
  alias OrbitalDynamics.CollectionLatencyObjectiveType
  alias OrbitalDynamics.TargetObservationObjectiveType

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_source_report_values: 1,
      merge_count_maps: 1,
      normalize_trust_boundaries: 1,
      source_report_trust_boundaries: 1,
      sum_report_count: 2
    ]

  # Objective satisfaction statuses counted under each status category.
  @status_groups [
    {"met", ~w(satisfied complete completed selected met)},
    {"unmet",
     ~w(unsatisfied not_satisfied not_met missing missed failed late overdue violated breached)},
    {"partial",
     ~w(partial shortfall insufficient below_target below_threshold under_target under_threshold gap has_gap at_risk needs_replan needs_refresh requires_attention degraded behind_plan)},
    {"candidate_available", ~w(candidate_found candidate_window_available viable_candidate)},
    {"no_candidate_window", ~w(no_candidate no_window no_viable_candidate)}
  ]

  @status_categories for {category, statuses} <- @status_groups,
                         status <- statuses,
                         into: %{},
                         do: {status, category}

  @downlink_gap_objectives ["downlink_completion", "required_downlink_completion"]
  @target_gap_objectives ["target_coverage", "coverage", "priority_commitment", "target_revisit"]

  ## Objective satisfaction

  def objective_satisfaction_report_input_summary([]), do: nil

  # Fields are computed in the order the summaries have always used, so malformed
  # input raises the same error as before.
  def objective_satisfaction_report_input_summary(sources) do
    summary(sources, "objective_satisfaction_report.v1", &satisfaction_trust_boundaries/1, fn
      reports ->
        gap_counts = %{
          "row_count" => sum_report_count(reports, &length(Map.get(&1, "rows", []))),
          "gap_row_count" =>
            satisfaction_row_count(reports, &ObjectiveSatisfaction.gap_status?(&1["status"])),
          "downlink_gap_row_count" =>
            satisfaction_row_count(reports, &gap_objective?(&1, @downlink_gap_objectives)),
          "target_gap_row_count" =>
            satisfaction_row_count(reports, &gap_objective?(&1, target_gap_objectives())),
          "collection_latency_gap_row_count" =>
            satisfaction_row_count(
              reports,
              &gap_objective?(&1, CollectionLatencyObjectiveType.aliases())
            )
        }

        status_counts = %{
          "status_counts" =>
            count_maps(reports, &satisfaction_rows/1, fn rows ->
              Counts.normalized_rows(rows, "status", &status_category/1)
            end),
          "objective_type_counts" =>
            count_maps(reports, &satisfaction_rows/1, &Counts.normalized_rows(&1, "objective"))
        }

        gap_counts
        |> Map.merge(status_counts)
        |> Map.merge(
          identity_counts(
            reports,
            &satisfaction_rows/1,
            &ObjectiveSatisfaction.station_id/1,
            &ObjectiveSatisfaction.source_activity_ids/1
          )
        )
    end)
  end

  defp satisfaction_rows(report) do
    report
    |> Map.get("rows", [])
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> Enum.map(&ObjectiveSatisfaction.normalize_row/1)
  end

  defp satisfaction_row_count(reports, predicate),
    do: sum_report_count(reports, &(&1 |> satisfaction_rows() |> Enum.count(predicate)))

  defp gap_objective?(row, objectives) do
    ObjectiveSatisfaction.gap_status?(row["status"]) and
      ObjectiveSatisfaction.objective_type(row) in objectives
  end

  defp target_gap_objectives,
    do: @target_gap_objectives ++ TargetObservationObjectiveType.aliases()

  defp status_category(status) when is_boolean(status), do: if(status, do: "met", else: "unmet")

  defp status_category(status) do
    status = NormalizedToken.value(status)
    Map.get(@status_categories, status) || status
  end

  defp satisfaction_trust_boundaries(%{"rows" => rows} = report) when is_list(rows),
    do: row_trust_boundaries(rows, report, &ObjectiveSatisfaction.trust_boundary/1)

  defp satisfaction_trust_boundaries(%{} = report), do: source_report_trust_boundaries([report])

  ## Objective tradeoff

  def objective_tradeoff_report_input_summary([]), do: nil

  def objective_tradeoff_report_input_summary(sources) do
    summary(sources, "objective_tradeoff_report.v1", &tradeoff_trust_boundaries/1, fn reports ->
      %{
        "row_count" => sum_report_count(reports, &length(ObjectiveTradeoff.report_rows(&1))),
        "downlink_gap_row_count" =>
          tradeoff_row_count(reports, &ObjectiveTradeoff.downlink_gap?/1),
        "target_gap_row_count" => tradeoff_row_count(reports, &ObjectiveTradeoff.target_gap?/1),
        "collection_latency_gap_row_count" =>
          tradeoff_row_count(reports, &ObjectiveTradeoff.collection_latency_gap?/1)
      }
      |> Map.merge(
        identity_counts(
          reports,
          &tradeoff_rows/1,
          &ObjectiveTradeoff.station_id/1,
          &ObjectiveTradeoff.source_activity_ids/1
        )
      )
    end)
  end

  defp tradeoff_rows(report),
    do: report |> ObjectiveTradeoff.report_rows() |> Enum.map(&EncodedValue.stringify_keys/1)

  defp tradeoff_row_count(reports, predicate),
    do: sum_report_count(reports, &(&1 |> tradeoff_rows() |> Enum.count(predicate)))

  defp tradeoff_trust_boundaries(%{} = report) do
    report
    |> ObjectiveTradeoff.report_rows()
    |> row_trust_boundaries(report, &ObjectiveTradeoff.trust_boundary/1)
  end

  ## Score terms

  def score_term_report_input_summary([]), do: nil

  def score_term_report_input_summary(sources) do
    summary(sources, "score_term_report.v1", &score_term_trust_boundaries/1, fn reports ->
      gap_counts = %{
        "row_count" => sum_report_count(reports, &length(Map.get(&1, "rows", []))),
        "downlink_gap_row_count" => score_term_row_count(reports, &ScoreTerm.downlink_gap?/1),
        "target_gap_row_count" => score_term_row_count(reports, &ScoreTerm.target_gap?/1),
        "collection_latency_gap_row_count" =>
          score_term_row_count(reports, &ScoreTerm.collection_latency_gap?/1)
      }

      # Every report's rows are read before any of them is counted.
      row_groups = Enum.map(reports, &score_term_rows/1)

      term_key_counts = %{
        "term_key_counts" =>
          count_identities(row_groups, & &1, &Enum.map(&1, fn row -> ScoreTerm.key(row) end))
      }

      gap_counts
      |> Map.merge(term_key_counts)
      |> Map.merge(
        identity_counts(
          row_groups,
          & &1,
          &ScoreTerm.station_id/1,
          &ScoreTerm.source_activity_ids/1
        )
      )
    end)
  end

  defp score_term_rows(report),
    do: report |> Map.get("rows", []) |> Enum.map(&EncodedValue.stringify_keys/1)

  defp score_term_row_count(reports, term_predicate) do
    sum_report_count(reports, fn report ->
      report
      |> score_term_rows()
      |> Enum.count(&(&1 |> ScoreTerm.key() |> NormalizedToken.value() |> term_predicate.()))
    end)
  end

  defp score_term_trust_boundaries(%{"rows" => rows} = report) when is_list(rows) do
    report
    |> score_term_rows()
    |> row_trust_boundaries(report, &ScoreTerm.trust_boundary/1)
  end

  defp score_term_trust_boundaries(%{} = report), do: source_report_trust_boundaries([report])

  ## Shared

  defp summary(sources, contract, report_trust_boundaries, family_fields) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    trust_boundaries =
      reports |> Enum.flat_map(report_trust_boundaries) |> normalize_trust_boundaries()

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => contract,
      "count" => length(sources),
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries
    }
    |> Map.merge(family_fields.(reports))
    |> compact_map()
  end

  # Ground station, target, collection and source activity counts of the rows each
  # group (a report, or rows already read from one) gives.
  defp identity_counts(groups, rows_fun, station_id_fun, source_activity_ids_fun) do
    %{
      "ground_station_counts" =>
        count_identities(groups, rows_fun, &Enum.map(&1, station_id_fun)),
      "target_counts" =>
        count_identities(
          groups,
          rows_fun,
          &Enum.flat_map(&1, fn row -> ObjectiveSatisfaction.target_ids(row) end)
        ),
      "collection_counts" =>
        count_identities(groups, rows_fun, fn rows ->
          Enum.flat_map(rows, &(ObjectiveSatisfaction.identity_values(&1, "collection_id") || []))
        end),
      "source_activity_id_counts" =>
        count_identities(groups, rows_fun, fn rows ->
          Enum.flat_map(rows, &(source_activity_ids_fun.(&1) || []))
        end)
    }
  end

  defp count_identities(groups, rows_fun, values_fun),
    do: count_maps(groups, rows_fun, &(&1 |> values_fun.() |> count_source_report_values()))

  defp count_maps(groups, rows_fun, counts_fun),
    do: groups |> Enum.map(&(&1 |> rows_fun.() |> counts_fun.())) |> merge_count_maps()

  # Row trust boundaries, each row defaulting to the boundary its report declares,
  # followed by the report's own.
  defp row_trust_boundaries(rows, report, trust_boundary_fun) do
    rows
    |> Enum.map(fn row ->
      row
      |> EncodedValue.stringify_keys()
      |> Map.put_new("_source_report_trust_boundary", report_trust_boundary(report))
    end)
    |> Enum.map(trust_boundary_fun)
    |> Kernel.++(source_report_trust_boundaries([report]))
  end

  defp report_trust_boundary(report) do
    report = EncodedValue.stringify_keys(report)

    Map.get(report, "trust_boundary") || get_in(report, ["provenance", "trust_boundary"]) ||
      get_in(report, ["metadata", "trust_boundary"]) ||
      get_in(report, ["assumptions", "trust_boundary"])
  end
end
