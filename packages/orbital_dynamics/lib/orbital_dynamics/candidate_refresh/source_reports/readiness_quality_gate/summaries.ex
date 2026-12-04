defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ReadinessQualityGate.Summaries do
  @moduledoc false

  # quality_gate_report.v1 reports rebuilt from artifact-only operational
  # quality gate summaries: the general summary and its unavailable resource,
  # operator training, schema validation and import readiness variants. Gate
  # status fields come from the summary's quality gate row ids by status when it
  # has them, else from the summary's own fields.

  alias OrbitalDynamics.Artifact.ContractRegistry

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1, merge_count_maps: 1, numeric_report_count: 2, sorted_string_values: 1]

  import OrbitalDynamics.CandidateRefresh.SourceReports.Collection,
    only: [field: 2, maybe_put: 3]

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @summaries [
    {:quality_gate, "operational_quality_gate_summary.v1", "artifact_only_quality_gate_summary"},
    {:unavailable_resource, "operational_quality_gate_unavailable_resource_summary.v1",
     "artifact_only_quality_gate_unavailable_resource_summary"},
    {:operator_training, "operational_quality_gate_operator_training_summary.v1",
     "artifact_only_quality_gate_operator_training_summary"},
    {:schema_validation, "operational_quality_gate_schema_validation_summary.v1",
     "artifact_only_quality_gate_schema_validation_summary"},
    {:import_readiness, "operational_quality_gate_import_readiness_summary.v1",
     "artifact_only_quality_gate_import_readiness_summary"}
  ]

  @statuses ["passed", "review_required", "analysis_only", "blocked"]

  @summary_row_ids_fields %{
    "passed" => "ready_quality_gate_row_ids",
    "review_required" => "review_required_quality_gate_row_ids",
    "analysis_only" => "analysis_only_quality_gate_row_ids",
    "blocked" => "blocked_quality_gate_row_ids"
  }

  @operator_training_fields [
    "operator_training_requirement_count",
    "operator_training_requirement_counts",
    "operator_training_requirement_ids",
    "required_operator_roles",
    "required_training_ids",
    "required_certification_ids",
    "required_qualification_ids",
    "review_only_quality_gate_row_ids",
    "operator_training_gate_ids"
  ]

  @schema_validation_fields [
    "schema_validation_pass_count",
    "schema_validation_fail_count",
    "schema_validation_error_count",
    "schema_validation_warning_count",
    "schema_validation_remediation_count",
    "schema_validation_status_counts",
    "schema_validation_status_ids",
    "failed_schema_validation_quality_gate_row_ids",
    "schema_validation_gate_ids"
  ]

  @import_readiness_metric_fields [
    "ready_for_import_count",
    "manifest_review_required_count",
    "blocked_import_count",
    "missing_import_count",
    "invalid_cadence_import_count",
    "current_freshness_count",
    "stale_freshness_count",
    "unknown_freshness_count",
    "freshness_status_counts",
    "freshness_status_ids",
    "schema_validation_pass_count",
    "schema_validation_fail_count",
    "schema_validation_error_count",
    "schema_validation_warning_count",
    "schema_validation_remediation_count",
    "schema_validation_status_counts",
    "import_status_counts",
    "import_status_ids",
    "cadence_import_status_counts",
    "cadence_import_status_ids"
  ]

  @import_readiness_impact_fields [
    "publication_status_counts",
    "dependency_impact_status_counts",
    "publication_authority_counts",
    "source_artifact_type_counts",
    "publication_ids",
    "source_artifact_ids",
    "supersedes_artifact_ids",
    "downstream_product_ids",
    "invalidated_downstream_product_ids",
    "dependency_impact_row_count",
    "impacted_dependency_activity_ids",
    "impacted_dependency_timeline_ids",
    "impacted_exclusive_with_activity_ids",
    "impacted_exclusive_with_timeline_ids",
    "timeline_diff_row_count",
    "timeline_diff_changed_count",
    "timeline_diff_review_required_count",
    "changed_field_counts",
    "changed_timeline_ids",
    "review_timeline_ids",
    "timeline_ids_by_changed_field"
  ]

  @import_readiness_row_context_fields [
    "stale_or_unknown_freshness_quality_gate_row_ids",
    "import_preparation_quality_gate_row_ids",
    "blocked_import_quality_gate_row_ids",
    "import_readiness_gate_ids",
    "trust_boundary",
    "trust_boundaries",
    "assumptions"
  ]

  @unavailable_resource_fields %{
    "resource_availability_reason_ids" => "unavailable_resource_reason_ids",
    "station_availability_reason_counts" => "station_availability_reason_counts",
    "station_availability_reason_ids" => "station_availability_reason_ids",
    "unavailable_resource_reason_ids" => "unavailable_resource_reason_ids",
    "resource_blocking_dimension_counts" => "resource_blocking_dimension_counts",
    "blocked_contact_ids_by_blocking_dimension" => "blocked_contact_ids_by_blocking_dimension",
    "blocked_contact_ids_by_spacecraft_id" => "blocked_contact_ids_by_spacecraft_id",
    "blocked_contact_ids_by_status" => "blocked_contact_ids_by_status",
    "resource_availability_gate_ids" => "resource_availability_gate_ids"
  }

  @doc "The report rebuilt from `summary` when it is a known quality gate summary, else nil."
  def report(summary) do
    case Enum.find(@summaries, fn {_kind, contract, model} ->
           summary?(summary, contract, model)
         end) do
      {kind, _contract, _model} -> report(kind, Collection.encode(summary, :lists))
      nil -> nil
    end
  end

  defp summary?(%{} = summary, contract, model) do
    schema_contract = field(summary, :schema_contract)
    summary_model = field(summary, :model)

    schema_contract in [nil, contract] and summary_model == model
  end

  defp summary?(_summary, _contract, _model), do: false

  defp report(:quality_gate, summary) do
    row_ids_by_status = Map.get(summary, "quality_gate_row_ids_by_status")
    gate_ids_by_status = Map.get(summary, "gate_ids_by_status", %{})
    derived_fields = quality_gate_fields(summary, row_ids_by_status, gate_ids_by_status)

    summary
    |> source_fields("preserved_operational_quality_gate_summary")
    |> Map.merge(%{
      "non_passed_quality_gate_row_ids" => summary["non_passed_quality_gate_row_ids"],
      "non_passed_gate_ids" => summary["non_passed_gate_ids"],
      "non_passed_gate_count" => summary["non_passed_gate_count"],
      "non_passed_rows" => summary["non_passed_rows"],
      "rows" => summary["rows"],
      "trust_boundary" => summary["trust_boundary"],
      "trust_boundaries" => summary["trust_boundaries"],
      "assumptions" => summary["assumptions"]
    })
    |> Map.merge(derived_fields)
    |> maybe_put("provenance", summary["provenance"])
    |> compact_map()
  end

  defp report(:unavailable_resource, summary) do
    row_ids_by_status = Map.get(summary, "quality_gate_row_ids_by_status")

    reason_counts =
      merge_count_maps([
        summary["unavailable_resource_reason_counts"],
        summary["station_availability_reason_counts"]
      ])

    gate_count = row_count(row_ids_by_status, summary["resource_availability_row_count"])

    pressure_count =
      reason_counts |> Map.values() |> Enum.filter(&is_integer/1) |> Enum.sum()

    source_metrics =
      Map.new(@unavailable_resource_fields, fn {key, field} -> {key, summary[field]} end)

    summary
    |> source_fields("preserved_operational_quality_gate_unavailable_resource_summary")
    |> Map.merge(
      summary
      |> status_fields(row_ids_by_status, status_from_row_ids(row_ids_by_status), gate_count)
      |> Map.merge(%{
        "resource_availability_pressure_count" => pressure_count,
        "resource_availability_reason_counts" => reason_counts
      })
    )
    |> Map.merge(source_metrics)
    |> Map.put("source_summary_validation_status", summary_validation_status(summary))
    |> maybe_put("provenance", summary["provenance"])
    |> compact_map()
  end

  defp report(:operator_training, summary) do
    row_ids_by_status = Map.get(summary, "quality_gate_row_ids_by_status")
    gate_count = row_count(row_ids_by_status, summary["operator_training_row_count"])
    status = status_from_row_ids(row_ids_by_status)

    summary
    |> source_fields("preserved_operational_quality_gate_operator_training_summary")
    |> Map.merge(
      summary
      |> status_fields(row_ids_by_status, status, gate_count)
      |> Map.put("operator_training_row_count", gate_count)
    )
    |> Map.merge(Map.new(@operator_training_fields, &{&1, summary[&1]}))
    |> maybe_put("provenance", summary["provenance"])
    |> compact_map()
  end

  defp report(:schema_validation, summary) do
    row_ids_by_status = Map.get(summary, "quality_gate_row_ids_by_status")
    gate_count = row_count(row_ids_by_status, summary["schema_validation_row_count"])
    status = schema_validation_status(summary)

    summary
    |> source_fields("preserved_operational_quality_gate_schema_validation_summary")
    |> Map.merge(
      summary
      |> status_fields(row_ids_by_status, status, gate_count)
      |> Map.put("schema_validation_row_count", gate_count)
    )
    |> Map.merge(Map.new(@schema_validation_fields, &{&1, summary[&1]}))
    |> maybe_put("provenance", summary["provenance"])
    |> compact_map()
  end

  defp report(:import_readiness, summary) do
    row_ids_by_status = Map.get(summary, "quality_gate_row_ids_by_status")
    status = import_readiness_status(summary, row_ids_by_status)
    row_ids = Map.new(@statuses, &{&1, import_readiness_row_ids(row_ids_by_status, summary, &1)})
    gate_count = row_count(row_ids_by_status, summary["import_readiness_row_count"])
    classification = import_classification(status)

    summary
    |> source_fields("preserved_operational_quality_gate_import_readiness_summary")
    |> Map.merge(%{
      "readiness_level" => readiness_level(classification),
      "import_classification" => classification,
      "status" => status,
      "gate_count" => gate_count,
      "passed_gate_count" => length(row_ids["passed"]),
      "review_gate_count" => length(row_ids["review_required"]),
      "analysis_gate_count" => length(row_ids["analysis_only"]),
      "blocked_gate_count" => length(row_ids["blocked"]),
      "gate_status_counts" => status_counts(summary["quality_gate_row_ids_by_status"]),
      "gate_classification_counts" =>
        classification_counts(summary["quality_gate_row_ids_by_status"]),
      "import_readiness_row_count" => gate_count,
      "quality_gate_row_ids_by_status" => row_ids_by_status || %{},
      "quality_gate_ids_by_status" => summary["quality_gate_ids_by_status"]
    })
    |> Map.merge(Map.new(@import_readiness_metric_fields, &{&1, summary[&1]}))
    |> Map.merge(Map.new(@import_readiness_impact_fields, &{&1, summary[&1]}))
    |> Map.merge(%{
      "review_required_quality_gate_row_ids" => row_ids["review_required"],
      "blocked_quality_gate_row_ids" => row_ids["blocked"],
      "ready_quality_gate_row_ids" => row_ids["passed"],
      "analysis_only_quality_gate_row_ids" => row_ids["analysis_only"]
    })
    |> Map.merge(Map.new(@import_readiness_row_context_fields, &{&1, summary[&1]}))
    |> maybe_put("provenance", summary["provenance"])
    |> compact_map()
  end

  defp source_fields(summary, model) do
    %{
      "schema_contract" => "quality_gate_report.v1",
      "model" => model,
      "source" => summary["source"],
      "source_summary_model" => summary["model"],
      "source_summary_schema_contract" => summary["schema_contract"],
      "source_artifact_type" => summary["source_artifact_type"],
      "source_artifact_id" => summary["source_artifact_id"],
      "source_quality_gate_report_id" => summary["source_quality_gate_report_id"],
      "source_readiness_report_id" => summary["source_readiness_report_id"]
    }
  end

  # Gate status fields of the unavailable resource, operator training and
  # schema validation summaries.
  defp status_fields(summary, row_ids_by_status, status, gate_count) do
    classification = import_classification(status)

    %{
      "readiness_level" => readiness_level(classification),
      "import_classification" => classification,
      "status" => status,
      "gate_count" => gate_count,
      "passed_gate_count" => status_count(row_ids_by_status, "passed"),
      "review_gate_count" => status_count(row_ids_by_status, "review_required"),
      "analysis_gate_count" => status_count(row_ids_by_status, "analysis_only"),
      "blocked_gate_count" => status_count(row_ids_by_status, "blocked"),
      "gate_status_counts" => status_counts(row_ids_by_status),
      "gate_classification_counts" => classification_counts(row_ids_by_status),
      "quality_gate_row_ids_by_status" => row_ids_by_status || %{},
      "quality_gate_ids_by_status" => Map.get(summary, "quality_gate_ids_by_status", %{}),
      "review_required_quality_gate_row_ids" => list_values(row_ids_by_status, "review_required"),
      "blocked_quality_gate_row_ids" => list_values(row_ids_by_status, "blocked"),
      "trust_boundary" => summary["trust_boundary"],
      "trust_boundaries" => summary["trust_boundaries"],
      "assumptions" => summary["assumptions"]
    }
  end

  # Gate status fields of the general summary: derived from row ids by status
  # when present, else the summary's own status fields and counts.
  defp quality_gate_fields(summary, %{} = row_ids_by_status, gate_ids_by_status) do
    status = status_from_row_ids(row_ids_by_status)
    classification = import_classification(status)

    %{
      "readiness_level" => readiness_level(classification),
      "import_classification" => classification,
      "status" => status,
      "gate_count" => row_count(row_ids_by_status, summary["gate_count"]),
      "passed_gate_count" => status_count(row_ids_by_status, "passed"),
      "review_gate_count" => status_count(row_ids_by_status, "review_required"),
      "analysis_gate_count" => status_count(row_ids_by_status, "analysis_only"),
      "blocked_gate_count" => status_count(row_ids_by_status, "blocked"),
      "gate_status_counts" => status_counts(row_ids_by_status),
      "gate_classification_counts" => classification_counts(row_ids_by_status)
    }
    |> Map.merge(quality_gate_id_fields(summary, row_ids_by_status, gate_ids_by_status))
  end

  defp quality_gate_fields(summary, row_ids_by_status, gate_ids_by_status) do
    [
      "readiness_level",
      "import_classification",
      "status",
      "gate_count",
      "passed_gate_count",
      "review_gate_count",
      "analysis_gate_count",
      "blocked_gate_count",
      "gate_status_counts",
      "gate_classification_counts"
    ]
    |> Map.new(&{&1, summary[&1]})
    |> Map.merge(quality_gate_id_fields(summary, row_ids_by_status, gate_ids_by_status))
  end

  defp quality_gate_id_fields(summary, row_ids_by_status, gate_ids_by_status) do
    %{
      "quality_gate_row_ids_by_status" => row_ids_by_status || %{},
      "quality_gate_ids_by_status" => gate_ids_by_status,
      "quality_gate_row_ids_by_classification" =>
        ids_by_classification(
          row_ids_by_status,
          summary["quality_gate_row_ids_by_classification"]
        ),
      "quality_gate_ids_by_classification" =>
        ids_by_classification(gate_ids_by_status, summary["gate_ids_by_classification"]),
      "review_required_quality_gate_row_ids" => list_values(row_ids_by_status, "review_required"),
      "blocked_quality_gate_row_ids" => list_values(row_ids_by_status, "blocked"),
      "ready_quality_gate_row_ids" => list_values(row_ids_by_status, "passed"),
      "analysis_only_quality_gate_row_ids" => list_values(row_ids_by_status, "analysis_only"),
      "review_required_gate_ids" => list_values(gate_ids_by_status, "review_required"),
      "blocked_gate_ids" => list_values(gate_ids_by_status, "blocked"),
      "passed_gate_ids" => list_values(gate_ids_by_status, "passed"),
      "analysis_only_gate_ids" => list_values(gate_ids_by_status, "analysis_only")
    }
  end

  defp summary_validation_status(summary) do
    case ContractRegistry.validate(summary) do
      {:ok, %{"status" => "pass"}} -> "pass"
      _validation -> "fail"
    end
  end

  defp schema_validation_status(summary) do
    cond do
      list_value(summary["blocked_quality_gate_row_ids"]) != [] or
        summary["schema_validation_import_blocked"] == true or
        positive_count?(summary, "schema_validation_fail_count") or
          positive_count?(summary, "schema_validation_error_count") ->
        "blocked"

      list_value(summary["review_required_quality_gate_row_ids"]) != [] or
        positive_count?(summary, "schema_validation_warning_count") or
          positive_count?(summary, "schema_validation_remediation_count") ->
        "review_required"

      true ->
        "passed"
    end
  end

  defp import_readiness_status(_summary, %{} = row_ids_by_status),
    do: status_from_row_ids(row_ids_by_status)

  defp import_readiness_status(summary, _row_ids_by_status) do
    cond do
      list_value(summary["blocked_quality_gate_row_ids"]) != [] or
        positive_count?(summary, "blocked_import_count") or
          positive_count?(summary, "invalid_cadence_import_count") ->
        "blocked"

      list_value(summary["analysis_only_quality_gate_row_ids"]) != [] ->
        "analysis_only"

      list_value(summary["review_required_quality_gate_row_ids"]) != [] or
        list_value(summary["stale_or_unknown_freshness_quality_gate_row_ids"]) != [] or
        list_value(summary["import_preparation_quality_gate_row_ids"]) != [] or
        positive_count?(summary, "manifest_review_required_count") or
        positive_count?(summary, "stale_freshness_count") or
          positive_count?(summary, "unknown_freshness_count") ->
        "review_required"

      true ->
        "passed"
    end
  end

  defp import_readiness_row_ids(%{} = row_ids_by_status, _summary, status),
    do: list_values(row_ids_by_status, status)

  defp import_readiness_row_ids(_row_ids_by_status, summary, status),
    do: list_value(summary[@summary_row_ids_fields[status]])

  defp positive_count?(summary, field), do: numeric_report_count(summary, field) > 0

  # -- gate status from row ids by status --------------------------------------

  defp status_from_row_ids(%{} = row_ids_by_status) do
    cond do
      list_values(row_ids_by_status, "blocked") != [] -> "blocked"
      list_values(row_ids_by_status, "analysis_only") != [] -> "analysis_only"
      list_values(row_ids_by_status, "review_required") != [] -> "review_required"
      true -> "passed"
    end
  end

  defp status_from_row_ids(_row_ids_by_status), do: "passed"

  defp import_classification("blocked"), do: "blocked"
  defp import_classification("analysis_only"), do: "analysis_only"
  defp import_classification("review_required"), do: "review_only"
  defp import_classification(_status), do: "importable"

  defp readiness_level("blocked"), do: "blocked"
  defp readiness_level("analysis_only"), do: "analysis_only"
  defp readiness_level("review_only"), do: "operator_review"
  defp readiness_level(_classification), do: "import_eligible"

  defp row_count(%{} = row_ids_by_status, _fallback_count) do
    row_ids_by_status
    |> Map.values()
    |> Enum.flat_map(&list_value/1)
    |> length()
  end

  defp row_count(_row_ids_by_status, fallback_count), do: fallback_count

  defp status_count(row_ids_by_status, status),
    do: row_ids_by_status |> list_values(status) |> length()

  defp status_counts(%{} = row_ids_by_status) do
    Enum.reduce(row_ids_by_status, %{}, fn {status, ids}, acc ->
      count = ids |> list_value() |> length()

      if count > 0, do: Map.put(acc, status, count), else: acc
    end)
  end

  defp status_counts(_row_ids_by_status), do: %{}

  defp classification_counts(%{} = row_ids_by_status) do
    Enum.reduce(row_ids_by_status, %{}, fn {status, ids}, acc ->
      count = ids |> list_value() |> length()
      classification = import_classification(status)

      if count > 0, do: Map.update(acc, classification, count, &(&1 + count)), else: acc
    end)
  end

  defp classification_counts(_row_ids_by_status), do: %{}

  defp ids_by_classification(%{} = ids_by_status, _fallback) do
    Enum.reduce(ids_by_status, %{}, fn {status, ids}, acc ->
      classification = status |> to_string() |> import_classification()
      normalized_ids = ids |> list_value() |> sorted_string_values()

      if normalized_ids == [] do
        acc
      else
        Map.update(acc, classification, normalized_ids, fn existing ->
          sorted_string_values(existing ++ normalized_ids)
        end)
      end
    end)
  end

  defp ids_by_classification(_ids_by_status, %{} = fallback), do: fallback
  defp ids_by_classification(_ids_by_status, _fallback), do: %{}

  defp list_values(%{} = values_by_key, key), do: values_by_key |> Map.get(key) |> list_value()
  defp list_values(_values_by_key, _key), do: []

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []
end
