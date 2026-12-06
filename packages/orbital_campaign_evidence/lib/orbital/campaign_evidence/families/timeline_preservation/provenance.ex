defmodule Orbital.CampaignEvidence.Families.TimelinePreservation.Provenance do
  @moduledoc """
  The provenance stage of the timeline preservation review rows.

  Unlike the other families this stage reads review rows, not a report summary, and it reads
  them as data: the input is `%{"package" => review package, "branch_package" => review package
  or nil}` (`operator_review_package.v2` maps; the branch package is the one built from the
  candidate source of a refresh). Building the packages is the caller's job
  (`Orbital.CampaignEvidence.Families.TimelinePreservation.Input`), so this module has no code
  dependency on operator review.
  """

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.Common.TokenEncoding, as: ValueEncoding

  # {output field, row field}: normalized token counts over the review rows
  @count_fields [
    {"required_operator_action_counts", "required_operator_action"},
    {"timeline_preservation_status_counts", "timeline_preservation_status"},
    {"protection_decision_counts", "timeline_preservation_protection_decision"},
    {"protection_category_counts", "timeline_preservation_protection_category"},
    {"protection_reason_counts", "timeline_preservation_protection_reason"}
  ]

  # {row group, row field, value}: each group reports `<group>_activity_ids` and
  # `<group>_timeline_ids`
  @id_groups [
    {"preservation_required", "timeline_preservation_status", "preservation_required"},
    {"review_required", "timeline_preservation_status", "review_required"},
    {"preserve", "timeline_preservation_protection_decision", "preserve"},
    {"review_change", "timeline_preservation_protection_decision", "review_change"}
  ]

  # {route field, row field}: sorted values per required operator action
  @route_fields [
    {"timeline_preservation_statuses", "timeline_preservation_status"},
    {"protection_decisions", "timeline_preservation_protection_decision"},
    {"protection_categories", "timeline_preservation_protection_category"}
  ]

  @doc "The provenance projection of the timeline preservation rows of `input`."
  def replay(input) do
    {rows, branch_rows?} = rows_with_source(input)

    {summary_source, replay_scope} =
      if branch_rows? do
        {
          "candidate_refresh.candidate_source.candidate_refresh_request.timeline_preservation",
          "timeline_preservation_candidate_source_review_provenance_only"
        }
      else
        {
          "candidate_refresh.review_provenance.timeline_preservation",
          "timeline_preservation_review_provenance_only"
        }
      end

    counts =
      Map.new(@count_fields, fn {output, field} ->
        {output, rows |> Enum.map(&Map.get(&1, field)) |> count_values()}
      end)

    activity_id_counts = count_ids(rows, "activity_id")
    timeline_id_counts = count_ids(rows, "timeline_id")

    groups =
      Map.new(@id_groups, fn {group, field, value} ->
        {group, Enum.filter(rows, &(&1[field] == value))}
      end)

    group_ids =
      Map.new(
        for {group, group_rows} <- groups,
            field <- ~w(activity timeline),
            do: {"#{group}_#{field}_ids", ids(group_rows, field <> "_id")}
      )

    action_routing = action_routing(rows)
    trust_boundaries = trust_boundaries(rows)

    %{
      "model" => "artifact_only_candidate_refresh_timeline_preservation_replay_summary",
      "source" => summary_source,
      "source_artifact_count" => length(source_paths(rows)),
      "source_report_row_count" => length(rows),
      "source_report_paths" => source_paths(rows),
      "source_summary_schema_contract_counts" =>
        rows |> Enum.map(&source_contract/1) |> count_values(),
      "source_summary_model_counts" => rows |> Enum.map(&source_model/1) |> count_values(),
      "activity_id_counts" => activity_id_counts,
      "timeline_id_counts" => timeline_id_counts,
      "action_routing" => action_routing,
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries,
      "branch_local_timeline_preservation_pressure" => rows != [],
      "branch_local_timeline_preservation_review_pressure" => groups["review_required"] != [],
      "branch_local_timeline_preservation_record_pressure" =>
        groups["preservation_required"] != [] or groups["preserve"] != [],
      "branch_local_timeline_preservation_action_pressure" => map_size(action_routing) > 0,
      "branch_local_timeline_preservation_routing_pressure" =>
        map_size(activity_id_counts) > 0 or map_size(timeline_id_counts) > 0,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_timeline_preservation_replay_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "timeline_preservation_application" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_preservation_replay_summary",
        "scheduler_write" => "not_performed_by_summary",
        "command_execution" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(counts)
    |> Map.merge(group_ids)
  end

  @prefix "source_report_timeline_preservation_"
  # {output suffix, replay summary field}
  @pressure_fields [
    {"branch_local_timeline_preservation_pressure",
     "branch_local_timeline_preservation_pressure"},
    {"branch_local_review_pressure", "branch_local_timeline_preservation_review_pressure"},
    {"branch_local_record_pressure", "branch_local_timeline_preservation_record_pressure"},
    {"branch_local_action_pressure", "branch_local_timeline_preservation_action_pressure"},
    {"branch_local_routing_pressure", "branch_local_timeline_preservation_routing_pressure"}
  ]

  @doc "The pressure flags of `replay(input)` under the source report prefix."
  def source_report_fields(input) do
    summary = replay(input)

    Map.new(@pressure_fields, fn {suffix, field} ->
      {@prefix <> suffix, Map.get(summary, field)}
    end)
  end

  @doc "The pressure flags when the refresh carries no timeline preservation input."
  def absent_fields,
    do: Map.new(@pressure_fields, fn {suffix, _field} -> {@prefix <> suffix, false} end)

  # The review rows of the candidate source's own package when it has any (relabelled to the
  # candidate source), else those of the refresh's package.
  defp rows_with_source(input) do
    branch_rows =
      input |> Map.get("branch_package") |> rows() |> Enum.map(&branch_replay_row/1)

    case branch_rows do
      [] -> {rows(Map.get(input, "package")), false}
      rows -> {rows, true}
    end
  end

  defp rows(%{} = package) do
    package
    |> Map.get("rows", [])
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.filter(&(&1["review_type"] == "timeline_preservation_review"))
  end

  defp rows(_package), do: []

  defp branch_replay_row(%{} = row) do
    Map.update(row, "source", nil, fn
      source when is_binary(source) ->
        String.replace_prefix(
          source,
          "candidate_refresh.",
          "candidate_source.candidate_refresh_request."
        )

      source ->
        source
    end)
  end

  defp action_routing(rows) do
    rows
    |> Enum.group_by(&Map.get(&1, "required_operator_action"))
    |> Map.drop([nil, "none"])
    |> Map.new(fn {action, action_rows} ->
      route =
        Map.new(@route_fields, fn {output, field} ->
          {output, action_rows |> Enum.map(&Map.get(&1, field)) |> sorted_string_values()}
        end)
        |> Map.merge(%{
          "review_count" => length(action_rows),
          "activity_ids" => ids(action_rows, "activity_id"),
          "timeline_ids" => ids(action_rows, "timeline_id")
        })

      {action, route}
    end)
  end

  defp source_contract(%{} = row) do
    source = Map.get(row, "source")
    source_state = Map.get(row, "source_timeline_preservation", %{})

    cond do
      is_binary(Map.get(source_state, "schema_contract")) ->
        Map.get(source_state, "schema_contract")

      is_binary(source) and String.ends_with?(source, ".status") ->
        "timeline_preservation_status.v1"

      is_binary(source) and String.ends_with?(source, ".rows") ->
        "timeline_preservation_report.v1"

      true ->
        nil
    end
  end

  defp source_model(%{} = row) do
    source = Map.get(row, "source")
    source_state = Map.get(row, "source_timeline_preservation", %{})

    cond do
      is_binary(Map.get(source_state, "model")) ->
        Map.get(source_state, "model")

      source_contract(row) == "timeline_preservation_status.v1" ->
        "artifact_only_lifecycle_preservation_status"

      is_binary(source) and String.ends_with?(source, ".rows") ->
        "artifact_only_lifecycle_preservation_summary"

      true ->
        nil
    end
  end

  defp source_paths(rows), do: rows |> Enum.map(&Map.get(&1, "source")) |> sorted_string_values()

  defp count_ids(rows, field), do: rows |> Enum.flat_map(&row_ids(&1, field)) |> count_values()

  defp ids(rows, field), do: rows |> Enum.flat_map(&row_ids(&1, field)) |> sorted_string_values()

  defp row_ids(%{} = row, "activity_id") do
    [row["activity_id"], get_in(row, ["source_timeline_preservation", "activity_id"])]
  end

  defp row_ids(%{} = row, "timeline_id") do
    [
      row["timeline_id"],
      row["subject_id"],
      get_in(row, ["source_timeline_preservation", "timeline_id"])
    ]
  end

  defp trust_boundaries(rows) do
    rows
    |> Enum.flat_map(fn row ->
      [
        Map.get(row, "trust_boundary"),
        get_in(row, ["provenance", "trust_boundary"]),
        get_in(row, ["metadata", "trust_boundary"])
        | List.wrap(Map.get(row, "trust_boundaries"))
      ]
    end)
    |> sorted_string_values()
  end

  defp count_values(values) do
    values
    |> Enum.map(&ValueEncoding.normalized_token/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
  end

  # Unlike SourceReportProjection's string lists, values are encoded with
  # Encoding.encode_value/1 (integers stay integers) rather than to_string/1.
  defp sorted_string_values(values) do
    values
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end
end
