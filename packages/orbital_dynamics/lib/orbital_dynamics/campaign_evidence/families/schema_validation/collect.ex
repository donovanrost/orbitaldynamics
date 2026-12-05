defmodule OrbitalDynamics.CampaignEvidence.Families.SchemaValidation.Collect do
  @moduledoc """
  Schema validation reports (`schema_validation_report.v1`) and the entries of schema validation
  batch reports (`schema_validation_batch_report.v1`), each of which is collected as a report of
  its own.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Collect, as: Engine
  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @scopes ["accepted_planning_state.", "mission_state."]
  @review %{type: "schema_validation_review", action: "review_schema_validation"}
  @counts ~w(error_count warning_count remediation_count errors warnings)

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    report_keys = Collect.keys(["schema_validation_report"])
    batch_keys = Collect.keys(["schema_validation_batch_report"])

    %{
      refresh: %{
        direct:
          {:paths,
           for(keys <- [report_keys, batch_keys], scope <- @scopes, key <- keys, do: scope <> key) ++
             report_keys ++ batch_keys},
        artifact_fields: report_keys ++ batch_keys,
        entries: &entries/2,
        report?: [&report?/1],
        review: &review_report/4
      },
      planner: %{keys: report_keys, order: :key_major, report_keys: report_keys ++ batch_keys}
    }
  end

  defp report?(report) do
    report["schema_contract"] in [nil, "schema_validation_report.v1"] and
      (report["status"] not in [nil, ""] or Enum.any?(@counts, &Map.has_key?(report, &1)))
  end

  defp batch_report?(report),
    do:
      report["schema_contract"] in [nil, "schema_validation_batch_report.v1"] and
        is_list(report["reports"])

  defp entries(path, value) do
    Engine.entries(path, value, fn entry_path, entry_value ->
      report = Encoding.encode_value(entry_value)

      cond do
        report?(report) -> {entry_path, report}
        batch_report?(report) -> batch_entries(entry_path, report)
        true -> nil
      end
    end)
  end

  defp batch_entries(path, batch) do
    trust_boundary = batch["trust_boundary"] || get_in(batch, ["provenance", "trust_boundary"])

    batch
    |> Map.get("reports", [])
    |> List.wrap()
    |> Enum.with_index()
    |> Enum.flat_map(fn {entry, index} ->
      entry = Encoding.encode_value(entry)

      case Encoding.encode_value(Map.get(entry, "report", %{})) do
        %{} = report when map_size(report) > 0 ->
          report =
            report
            |> Map.put_new("artifact_path", entry["path"])
            |> Map.put("batch_entry_path", entry["path"])
            |> put_trust_boundary(trust_boundary)

          entries("#{path}.reports[#{index}].report", report)

        _report ->
          []
      end
    end)
  end

  defp put_trust_boundary(report, trust_boundary) when trust_boundary in [nil, ""], do: report

  defp put_trust_boundary(report, trust_boundary),
    do: Map.put_new(report, "trust_boundary", trust_boundary)

  ## Review rows

  defp review_report(_kind, matcher, path, container) do
    container = Encoding.encode_value(container)

    case Engine.matching_rows(container, matcher, @review) do
      [] ->
        nil

      rows ->
        report =
          case Engine.embedded_reports(rows, "source_schema_validation_report") do
            [embedded | _reports] -> Encoding.encode_value(embedded)
            [] -> report_fields(rows)
          end

        {"#{path}.rows.source_schema_validation_report",
         report
         |> Map.put("source", "preserved_schema_validation_review_rows")
         |> Engine.with_provenance(container)}
    end
  end

  defp report_fields(rows) do
    errors = issues(rows, &error_row?/1)
    warnings = issues(rows, &(&1["issue_severity"] == "warning"))
    remediation = rows |> Enum.map(&remediation_from_row/1) |> Enum.reject(&(&1 == %{}))

    Encoding.compact_map(%{
      "schema_contract" => "schema_validation_report.v1",
      "model" => "preserved_schema_validation_review_rows",
      "validation_mode" => row_value(rows, ["validation_mode"]),
      "validated_contract" => row_value(rows, ["validated_contract", "subject_id"]),
      "validated_artifact_family" => row_value(rows, ["validated_artifact_family"]),
      "status" => status_from_rows(rows),
      "error_count" => length(errors),
      "warning_count" => length(warnings),
      "errors" => errors,
      "warnings" => warnings,
      "artifact_path" => row_value(rows, ["artifact_path"]),
      "remediation_count" => length(remediation),
      "remediation" => remediation
    })
  end

  defp issues(rows, row?) do
    rows
    |> Enum.filter(row?)
    |> Enum.map(&issue_from_row/1)
    |> Enum.reject(&(&1 == %{}))
  end

  defp error_row?(row) do
    row["issue_severity"] in [nil, "", "error"] and
      (row["validation_status"] == "fail" or row["schema_validation_gate_status"] == "fail" or
         row["issue_path"] not in [nil, ""] or is_map(row["source_validation_issue"]))
  end

  defp issue_from_row(row) do
    row
    |> embedded("source_validation_issue")
    |> Map.put_new("severity", row["issue_severity"])
    |> Map.put_new("path", row["issue_path"])
    |> Map.put_new("message", row["issue_message"])
    |> Encoding.compact_map()
  end

  defp remediation_from_row(row) do
    row
    |> embedded("source_validation_remediation")
    |> Map.put_new("path", row["issue_path"])
    |> Map.put_new("category", row["remediation_category"])
    |> Map.put_new("action", row["remediation_action"])
    |> Map.put_new("source_message", row["issue_message"])
    |> Encoding.compact_map()
  end

  defp embedded(row, key) do
    case row[key] do
      %{} = embedded -> Encoding.encode_value(embedded)
      _embedded -> %{}
    end
  end

  defp status_from_rows(rows) do
    cond do
      Enum.any?(rows, &error_row?/1) -> "fail"
      status = row_value(rows, ["validation_status", "schema_validation_gate_status"]) -> status
      true -> "fail"
    end
  end

  defp row_value(rows, fields) do
    Enum.find_value(rows, fn row ->
      Enum.find_value(fields, fn field ->
        case Map.get(row, field) do
          value when value in [nil, ""] -> nil
          value -> value
        end
      end)
    end)
  end
end
