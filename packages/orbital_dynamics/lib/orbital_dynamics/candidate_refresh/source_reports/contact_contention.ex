defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ContactContention do
  @moduledoc false

  # contact_contention_report.v1 reports: direct and result artifact reports
  # (including the one a result artifact's contact allocation report nests), and
  # the contact contention review rows of review packages and import manifests.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactNetworkCollection, as: Collection
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks

  @fields ["source_contact_contention_report", "contact_contention_report"]
  @review {"contact_contention_review", "review_contact_contention", "source_contact_contention"}

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: @fields,
      result_artifact:
        [:artifact | @fields] ++ [["contact_allocation_report", "contact_contention_report"]],
      review: &review_report/3,
      entries: &entries/2,
      report?: &report?/1
    )
  end

  def entries(path, value) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      report = Collection.stringify_keys(entry_value)

      if report?(report) do
        {entry_path, report}
      end
    end)
  end

  def report?(%{} = report) do
    conflict_groups = Map.get(report, "conflict_groups") || Map.get(report, :conflict_groups)

    invalid_contact_inputs =
      Map.get(report, "invalid_contact_inputs") || Map.get(report, :invalid_contact_inputs)

    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    (is_list(conflict_groups) or is_list(invalid_contact_inputs)) and
      schema_contract in [nil, "contact_contention_report.v1"]
  end

  def report?(_report), do: false

  defp review_report(artifact_key, path, container),
    do: Collection.review_report(artifact_key, path, container, @review, &row/1, &report/4)

  defp row(row) do
    Collection.review_row(row, ["source_contention_group", "source_invalid_contact_input"], [
      {"id", row["subject_id"] || row["contact_id"]},
      {"contact_id", row["contact_id"] || row["subject_id"]},
      {"required_operator_action", row["required_operator_action"]},
      {"approval_status", row["approval_status"]}
    ])
  end

  # Rows are review rows rebuilt from key-stringified rows.
  defp report(path, source, rows, artifact) do
    {invalid_inputs, conflict_groups} = Enum.split_with(rows, &invalid_input_row?/1)

    report =
      Collection.report(
        %{
          "schema_contract" => "contact_contention_report.v1",
          "model" => "preserved_contact_contention_review_rows",
          "source" => source,
          "conflict_groups" => conflict_groups,
          "conflict_group_count" => length(conflict_groups),
          "invalid_contact_inputs" => invalid_inputs,
          "invalid_contact_input_count" => length(invalid_inputs),
          "invalid_contact_input_ids" =>
            Enum.map(
              invalid_inputs,
              &contact_id(&1["contact_id"] || &1["id"] || &1["subject_id"])
            )
        },
        artifact
      )

    {path, report}
  end

  defp invalid_input_row?(%{} = row) do
    row["invalid_contact_input"] == true or row["invalid_contact_input_reason"] not in [nil, ""]
  end

  defp contact_id(nil), do: nil
  defp contact_id(value) when is_binary(value), do: if(value == "", do: nil, else: value)
  defp contact_id(value) when is_atom(value), do: Atom.to_string(value)
  defp contact_id(value) when is_integer(value), do: Integer.to_string(value)
  defp contact_id(_value), do: nil
end
