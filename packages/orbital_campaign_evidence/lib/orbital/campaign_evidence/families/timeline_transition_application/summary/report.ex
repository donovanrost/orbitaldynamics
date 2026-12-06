defmodule Orbital.CampaignEvidence.Families.TimelineTransitionApplication.Summary.Report do
  @moduledoc false
  # Values read from one `timeline_transition_application_report.v2` input. A report
  # that is itself a `timeline_transition_application_summary.v2` is read from its
  # top-level fields; otherwise its `applications` rows are counted, falling back to
  # the top-level fields when it has none.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.StableIds

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_source_report_values: 1,
      normalize_trust_boundaries: 1,
      numeric_report_count: 2,
      report_count: 1,
      source_report_trust_boundaries: 1
    ]

  @summary_contract "timeline_transition_application_summary.v2"

  def schema_contract(report) do
    Map.get(report, "source_summary_schema_contract") || Map.get(report, "schema_contract")
  end

  def summary_source?(%{} = report), do: schema_contract(report) == @summary_contract
  def summary_source?(_report), do: false

  def source_row_count(report) do
    if summary_source?(report) do
      first_count(report, ["source_report_row_count", "row_count", "application_count"])
    else
      application_row_count_or(report, &first_count(&1, ["row_count", "application_count"]))
    end
  end

  def application_count(report) do
    if summary_source?(report) do
      numeric_report_count(report, "application_count")
    else
      application_row_count_or(report, &numeric_report_count(&1, "application_count"))
    end
  end

  def trust_boundaries(%{"applications" => applications} = report)
      when is_list(applications) do
    applications
    |> Enum.flat_map(&application_trust_boundaries/1)
    |> Kernel.++([
      Map.get(report, "trust_boundary"),
      get_in(report, ["provenance", "trust_boundary"])
    ])
    |> normalize_trust_boundaries()
  end

  def trust_boundaries(%{} = report), do: source_report_trust_boundaries([report])

  # Counts the report's `field`, or the application rows matching `row_predicate`.
  def count(report, field, row_predicate) do
    if summary_source?(report) do
      numeric_report_count(report, field)
    else
      case application_rows(report) do
        [] -> numeric_report_count(report, field)
        rows -> Enum.count(rows, row_predicate)
      end
    end
  end

  # The report's `field` count map, or the application rows counted by `row_field`.
  def value_counts(report, field, row_field) do
    if summary_source?(report) do
      Map.get(report, field)
    else
      case application_rows(report) do
        [] -> Map.get(report, field)
        rows -> row_value_counts(rows, row_field)
      end
    end
  end

  def selected_activity_count(report),
    do: count(report, "selected_activity_count", &selected?/1)

  def selected_activity_id_counts(report) do
    if summary_source?(report) do
      listed_value_counts(report, "selected_activity_ids")
    else
      application_id_counts(report, "selected_activity_id_counts", fn rows ->
        Enum.flat_map(rows, &(selected_activity_ids(&1) || []))
      end)
    end
  end

  def review_activity_id_counts(report) do
    if summary_source?(report) do
      listed_value_counts(report, "review_activity_ids")
    else
      application_id_counts(report, "review_activity_id_counts", fn rows ->
        rows
        |> Enum.filter(&integrity_review?/1)
        |> Enum.flat_map(&review_activity_ids/1)
      end)
    end
  end

  def selected_integrity_review_count(report) do
    if summary_source?(report) do
      numeric_report_count(report, "selected_timeline_integrity_review_count")
    else
      report |> integrity_rows() |> Enum.count(&integrity_review?/1)
    end
  end

  def selected_integrity_issue_count(report) do
    if summary_source?(report) do
      numeric_report_count(report, "selected_timeline_integrity_issue_count")
    else
      report
      |> integrity_rows()
      |> Enum.map(&row_integer(&1, "timeline_integrity_issue_count"))
      |> Enum.sum()
    end
  end

  def selected_integrity_issue_type_counts(report) do
    if summary_source?(report) do
      report
      |> Map.get("selected_timeline_integrity_issue_types", [])
      |> count_source_report_values()
    else
      report
      |> integrity_rows()
      |> Enum.flat_map(&(Map.get(&1, "timeline_integrity_issue_types") |> List.wrap()))
      |> count_source_report_values()
    end
  end

  defp selected?(row) do
    present?(row["selected_activity"]) or row["application_status"] == "selected"
  end

  def review_required?(row) do
    row["requires_operator_review"] == true or withheld_review?(row) or
      row["required_operator_action"] not in [nil, "", "none"]
  end

  def preserved_source?(row) do
    row["application_status"] == "source_preserved_pending_review" or
      row["transition_decision"] == "preserve_source"
  end

  def recorded_replacement?(row), do: row["application_status"] == "replacement_recorded"

  def withheld_review?(row) do
    row["application_status"] in ["operator_review_required", "withheld_review"]
  end

  def duplicate_identity?(row) do
    row["timeline_identity_collision"] == true or
      row["duplicate_timeline_identity_scope"] in [
        "source",
        "replacement",
        "source_and_replacement"
      ]
  end

  def duplicate_source_identity?(row), do: duplicate_identity_scope?(row, "source")
  def duplicate_replacement_identity?(row), do: duplicate_identity_scope?(row, "replacement")

  defp duplicate_identity_scope?(row, scope) do
    case row["duplicate_timeline_identity_scope"] do
      ^scope -> true
      "source_and_replacement" when scope in ["source", "replacement"] -> true
      _scope -> false
    end
  end

  defp application_rows(report) do
    report
    |> Map.get("applications", [])
    |> Enum.map(&EncodedValue.stringify_keys/1)
  end

  defp application_row_count_or(report, fallback) do
    case report |> application_rows() |> length() do
      0 -> fallback.(report)
      count -> count
    end
  end

  defp first_count(report, fields) do
    fields
    |> Enum.find_value(fn field ->
      case Map.get(report, field) do
        value when is_number(value) or is_binary(value) -> report_count(value)
        _value -> nil
      end
    end)
    |> Kernel.||(0)
  end

  defp row_value_counts(rows, field) do
    rows
    |> Enum.map(&Map.get(&1, field))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  defp listed_value_counts(report, field) do
    report
    |> Map.get(field)
    |> List.wrap()
    |> count_source_report_values()
  end

  defp application_id_counts(report, field, row_ids) do
    case application_rows(report) do
      [] -> Map.get(report, field)
      rows -> rows |> row_ids.() |> count_source_report_values()
    end
  end

  defp application_trust_boundaries(application) do
    application = EncodedValue.stringify_keys(application)

    [
      application["trust_boundary"],
      get_in(application, ["provenance", "trust_boundary"]),
      get_in(application, ["source_timeline_diff", "trust_boundary"]),
      get_in(application, ["source_timeline_diff", "provenance", "trust_boundary"]),
      get_in(application, ["selected_activity", "trust_boundary"]),
      get_in(application, ["selected_activity", "provenance", "trust_boundary"])
    ]
  end

  defp selected_activity_ids(row) do
    [
      row["selected_activity_id"],
      row["selected_activity_ids"],
      activity_id(row["selected_activity"]),
      get_in(row, ["selected_activity", "activity_id"]),
      get_in(row, ["selected_activity", "id"]),
      get_in(row, ["selected_activity", "timeline_identity", "activity_id"]),
      get_in(row, ["selected_activity", "timeline_identity", "id"])
    ]
    |> stable_ids()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp review_activity_ids(row) do
    stable_ids([
      row["activity_id"],
      row["review_activity_ids"],
      row["source_activity_id"],
      row["replacement_activity_id"],
      row["source_activity_ids"],
      row["replacement_activity_ids"],
      activity_id(row["source_activity"]),
      activity_id(row["replacement_activity"]),
      get_in(row, ["source_timeline_diff", "source_activity_id"]),
      get_in(row, ["source_timeline_diff", "replacement_activity_id"])
    ])
  end

  defp stable_ids(ids) do
    ids
    |> List.flatten()
    |> Enum.map(&StableIds.stable_id_or_nil/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp activity_id(%{} = activity) do
    activity = EncodedValue.stringify_keys(activity)

    StableIds.stable_id_or_nil(
      activity["activity_id"] ||
        activity["id"] ||
        get_in(activity, ["timeline_identity", "activity_id"]) ||
        get_in(activity, ["timeline_identity", "id"])
    )
  end

  defp activity_id(_activity), do: nil

  # Selected activities carry their own timeline integrity; reports without them
  # carry it on the application rows as `selected_timeline_integrity_*` fields.
  defp integrity_rows(report) do
    selected_activities =
      report
      |> Map.get("selected_activities", [])
      |> Enum.map(&EncodedValue.stringify_keys/1)

    if selected_activities == [] do
      report
      |> application_rows()
      |> Enum.filter(&integrity_context?/1)
      |> Enum.map(&application_integrity_row/1)
    else
      selected_activities
    end
  end

  defp integrity_context?(%{} = row) do
    row["selected_timeline_integrity_status"] not in [nil, ""] or
      row["selected_timeline_integrity_issue_count"] not in [nil, ""] or
      List.wrap(row["selected_timeline_integrity_issue_types"]) != [] or
      List.wrap(row["selected_timeline_integrity_issues"]) != []
  end

  defp integrity_context?(_row), do: false

  defp application_integrity_row(row) do
    compact_map(%{
      "timeline_integrity_status" => Map.get(row, "selected_timeline_integrity_status"),
      "timeline_integrity_issue_count" => Map.get(row, "selected_timeline_integrity_issue_count"),
      "timeline_integrity_issue_types" => Map.get(row, "selected_timeline_integrity_issue_types"),
      "timeline_integrity_issues" => Map.get(row, "selected_timeline_integrity_issues"),
      "required_operator_action" => Map.get(row, "required_operator_action")
    })
  end

  defp integrity_review?(%{} = row) do
    NormalizedToken.value(Map.get(row, "timeline_integrity_status")) == "review_required" or
      row_integer(row, "timeline_integrity_issue_count") > 0 or
      List.wrap(Map.get(row, "timeline_integrity_issue_types")) != [] or
      Map.get(row, "required_operator_action") == "review_timeline_integrity"
  end

  defp integrity_review?(_row), do: false

  defp row_integer(%{} = row, field) do
    case Map.get(row, field) do
      value when is_integer(value) -> value
      value when is_float(value) -> trunc(value)
      value when is_binary(value) -> parse_integer(value)
      _value -> 0
    end
  end

  defp row_integer(_row, _field), do: 0

  defp parse_integer(value) do
    case Integer.parse(String.trim(value)) do
      {integer, ""} -> integer
      _parse -> 0
    end
  end

  defp present?(%{} = value), do: map_size(value) > 0
  defp present?(values) when is_list(values), do: values != []
  defp present?(value), do: value not in [nil, "", false]
end
