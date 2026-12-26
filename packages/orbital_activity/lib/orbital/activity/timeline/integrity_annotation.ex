defmodule Orbital.Activity.Timeline.IntegrityAnnotation do
  @moduledoc """
  Annotates timeline rows with dependency, exclusivity and duplicate-identity integrity issues.
  """

  def annotate(rows, validate_missing_dependencies?) do
    if Enum.any?(rows, &references?/1) do
      check(rows, validate_missing_dependencies?)
    else
      rows
    end
  end

  defp references?(row) do
    is_map_key(row, "dependency_activity_ids") or is_map_key(row, "dependency_timeline_ids") or
      is_map_key(row, "exclusive_with_activity_ids") or
      is_map_key(row, "exclusive_with_timeline_ids") or
      is_map_key(row, "duplicate_dependency_activity_ids") or
      is_map_key(row, "duplicate_dependency_timeline_ids") or
      is_map_key(row, "duplicate_exclusivity_activity_ids") or
      is_map_key(row, "duplicate_exclusivity_timeline_ids") or
      is_map_key(row, "exclusivity_group") or
      match?(%{"activity_context" => %{"exclusivity_group" => _}}, row)
  end

  defp check(rows, validate_missing_dependencies?) do
    by_activity_id = Map.new(rows, &{&1["activity_id"], &1})
    by_timeline_id = Map.new(rows, &{&1["timeline_id"], &1})

    by_activity_dependency =
      dependency_graph(rows, "activity_id", "dependency_activity_ids")

    by_timeline_dependency =
      dependency_graph(rows, "timeline_id", "dependency_timeline_ids")

    rows
    |> Enum.map(fn row ->
      issues =
        timeline_integrity_issues(
          row,
          rows,
          by_activity_id,
          by_timeline_id,
          by_activity_dependency,
          by_timeline_dependency,
          validate_missing_dependencies?
        )

      annotate_timeline_integrity_row(row, issues)
    end)
  end

  defp timeline_integrity_issues(
         row,
         rows,
         by_activity_id,
         by_timeline_id,
         by_activity_dependency,
         by_timeline_dependency,
         validate_missing_dependencies?
       ) do
    dependency_integrity_issues(
      row,
      by_activity_id,
      by_timeline_id,
      by_activity_dependency,
      by_timeline_dependency,
      validate_missing_dependencies?
    ) ++
      exclusivity_integrity_issues(row, rows, by_activity_id, by_timeline_id)
  end

  defp annotate_timeline_integrity_row(row, []), do: row

  defp annotate_timeline_integrity_row(row, issues) do
    issue_types = issues |> Enum.map(& &1["type"]) |> Enum.uniq() |> Enum.sort()

    fields =
      %{
        "timeline_integrity_status" => "review_required",
        "timeline_integrity_issue_count" => length(issues),
        "timeline_integrity_issue_types" => issue_types,
        "timeline_integrity_issues" => issues,
        "missing_dependency_activity_ids" => issue_ids(issues, "missing_dependency_activity_id"),
        "missing_dependency_timeline_ids" => issue_ids(issues, "missing_dependency_timeline_id"),
        "self_dependency_activity_ids" => issue_ids(issues, "self_dependency_activity_id"),
        "self_dependency_timeline_ids" => issue_ids(issues, "self_dependency_timeline_id"),
        "duplicate_dependency_activity_ids" =>
          issue_ids(issues, "duplicate_dependency_activity_id"),
        "duplicate_dependency_timeline_ids" =>
          issue_ids(issues, "duplicate_dependency_timeline_id"),
        "duplicate_exclusivity_activity_ids" =>
          issue_ids(issues, "duplicate_exclusivity_activity_id"),
        "duplicate_exclusivity_timeline_ids" =>
          issue_ids(issues, "duplicate_exclusivity_timeline_id"),
        "dependency_cycle_activity_ids" => issue_ids(issues, "dependency_cycle_activity_id"),
        "dependency_cycle_timeline_ids" => issue_ids(issues, "dependency_cycle_timeline_id"),
        "dependency_order_violation_activity_ids" =>
          issue_ids(issues, "dependency_order_violation_activity_id"),
        "dependency_order_violation_timeline_ids" =>
          issue_ids(issues, "dependency_order_violation_timeline_id"),
        "exclusivity_violation_activity_ids" =>
          issue_ids(issues, "exclusivity_violation_activity_id"),
        "exclusivity_violation_timeline_ids" =>
          issue_ids(issues, "exclusivity_violation_timeline_id"),
        "exclusivity_violation_group" => issue_value(issues, "exclusivity_violation_group")
      }
      |> Orbital.Artifact.Encoding.compact_map()

    row
    |> maybe_supersede_for_timeline_integrity()
    |> Map.merge(fields)
  end

  defp maybe_supersede_for_timeline_integrity(
         %{"required_operator_action" => "review_duplicate_timeline_identity"} = row
       ) do
    row
  end

  defp maybe_supersede_for_timeline_integrity(row) do
    row
    |> Map.put_new("superseded_required_operator_action", row["required_operator_action"])
    |> Map.put_new("superseded_operator_action_reason", row["operator_action_reason"])
    |> Map.put("required_operator_action", "review_timeline_integrity")
    |> Map.put("operator_action_reason", "timeline_integrity_issue")
  end

  defp dependency_integrity_issues(
         row,
         by_activity_id,
         by_timeline_id,
         by_activity_dependency,
         by_timeline_dependency,
         validate_missing_dependencies?
       ) do
    activity_dependency_issues(
      row,
      by_activity_id,
      by_activity_dependency,
      validate_missing_dependencies?
    ) ++
      timeline_dependency_issues(
        row,
        by_timeline_id,
        by_timeline_dependency,
        validate_missing_dependencies?
      )
  end

  defp activity_dependency_issues(
         row,
         by_activity_id,
         by_activity_dependency,
         validate_missing_dependencies?
       ) do
    duplicate_reference_issues(
      row,
      "duplicate_dependency_activity_ids",
      "duplicate_dependency_activity",
      "duplicate_dependency_activity_id"
    ) ++
      (row
       |> Orbital.Activity.Timeline.Normalize.list_value("dependency_activity_ids")
       |> Enum.flat_map(fn dependency_id ->
         cond do
           dependency_id == row["activity_id"] ->
             [
               Orbital.Activity.Timeline.Integrity.issue(
                 "self_dependency_activity",
                 %{
                   "self_dependency_activity_id" => dependency_id
                 }
               )
             ]

           validate_missing_dependencies? and not Map.has_key?(by_activity_id, dependency_id) ->
             [
               Orbital.Activity.Timeline.Integrity.issue(
                 "missing_dependency_activity",
                 %{
                   "missing_dependency_activity_id" => dependency_id
                 }
               )
             ]

           dependency_cycle?(by_activity_dependency, dependency_id, row["activity_id"]) ->
             [
               Orbital.Activity.Timeline.Integrity.issue(
                 "dependency_cycle",
                 %{
                   "dependency_cycle_activity_id" => dependency_id
                 }
               )
             ]

           Map.has_key?(by_activity_id, dependency_id) and
               dependency_order_violation?(Map.fetch!(by_activity_id, dependency_id), row) ->
             [
               Orbital.Activity.Timeline.Integrity.issue(
                 "dependency_order_violation",
                 %{
                   "dependency_order_violation_activity_id" => dependency_id
                 }
               )
             ]

           true ->
             []
         end
       end))
  end

  defp timeline_dependency_issues(
         row,
         by_timeline_id,
         by_timeline_dependency,
         validate_missing_dependencies?
       ) do
    duplicate_reference_issues(
      row,
      "duplicate_dependency_timeline_ids",
      "duplicate_dependency_timeline",
      "duplicate_dependency_timeline_id"
    ) ++
      (row
       |> Orbital.Activity.Timeline.Normalize.list_value("dependency_timeline_ids")
       |> Enum.flat_map(fn dependency_id ->
         cond do
           dependency_id == row["timeline_id"] ->
             [
               Orbital.Activity.Timeline.Integrity.issue(
                 "self_dependency_timeline",
                 %{
                   "self_dependency_timeline_id" => dependency_id
                 }
               )
             ]

           validate_missing_dependencies? and not Map.has_key?(by_timeline_id, dependency_id) ->
             [
               Orbital.Activity.Timeline.Integrity.issue(
                 "missing_dependency_timeline",
                 %{
                   "missing_dependency_timeline_id" => dependency_id
                 }
               )
             ]

           dependency_cycle?(by_timeline_dependency, dependency_id, row["timeline_id"]) ->
             [
               Orbital.Activity.Timeline.Integrity.issue(
                 "dependency_cycle",
                 %{
                   "dependency_cycle_timeline_id" => dependency_id
                 }
               )
             ]

           Map.has_key?(by_timeline_id, dependency_id) and
               dependency_order_violation?(Map.fetch!(by_timeline_id, dependency_id), row) ->
             [
               Orbital.Activity.Timeline.Integrity.issue(
                 "dependency_order_violation",
                 %{
                   "dependency_order_violation_timeline_id" => dependency_id
                 }
               )
             ]

           true ->
             []
         end
       end))
  end

  defp dependency_graph(rows, id_field, dependency_field) do
    Map.new(rows, fn row ->
      {row[id_field], Orbital.Activity.Timeline.Normalize.list_value(row, dependency_field)}
    end)
  end

  defp dependency_cycle?(_graph, nil, _target_id), do: false
  defp dependency_cycle?(_graph, dependency_id, dependency_id), do: false

  defp dependency_cycle?(graph, dependency_id, target_id) do
    dependency_path?(graph, dependency_id, target_id, MapSet.new())
  end

  defp dependency_path?(_graph, current_id, current_id, _visited), do: true

  defp dependency_path?(graph, current_id, target_id, visited) do
    cond do
      is_nil(current_id) or is_nil(target_id) ->
        false

      MapSet.member?(visited, current_id) ->
        false

      true ->
        graph
        |> Map.get(current_id, [])
        |> Enum.any?(&dependency_path?(graph, &1, target_id, MapSet.put(visited, current_id)))
    end
  end

  defp exclusivity_integrity_issues(row, rows, by_activity_id, by_timeline_id) do
    explicit_activity_exclusivity_issues(row, by_activity_id) ++
      explicit_timeline_exclusivity_issues(row, by_timeline_id) ++
      exclusivity_group_issues(row, rows)
  end

  defp explicit_activity_exclusivity_issues(row, by_activity_id) do
    duplicate_reference_issues(
      row,
      "duplicate_exclusivity_activity_ids",
      "duplicate_exclusivity_activity",
      "duplicate_exclusivity_activity_id"
    ) ++
      (row
       |> Orbital.Activity.Timeline.Normalize.list_value("exclusive_with_activity_ids")
       |> Enum.flat_map(fn exclusive_id ->
         case Map.get(by_activity_id, exclusive_id) do
           nil ->
             []

           other ->
             if overlap?(row, other) do
               [
                 Orbital.Activity.Timeline.Integrity.issue(
                   "exclusivity_overlap",
                   %{
                     "exclusivity_violation_activity_id" => exclusive_id,
                     "exclusivity_violation_timeline_id" => other["timeline_id"]
                   }
                 )
               ]
             else
               []
             end
         end
       end))
  end

  defp explicit_timeline_exclusivity_issues(row, by_timeline_id) do
    duplicate_reference_issues(
      row,
      "duplicate_exclusivity_timeline_ids",
      "duplicate_exclusivity_timeline",
      "duplicate_exclusivity_timeline_id"
    ) ++
      (row
       |> Orbital.Activity.Timeline.Normalize.list_value("exclusive_with_timeline_ids")
       |> Enum.flat_map(fn exclusive_id ->
         case Map.get(by_timeline_id, exclusive_id) do
           nil ->
             []

           other ->
             if overlap?(row, other) do
               [
                 Orbital.Activity.Timeline.Integrity.issue(
                   "exclusivity_overlap",
                   %{
                     "exclusivity_violation_activity_id" => other["activity_id"],
                     "exclusivity_violation_timeline_id" => exclusive_id
                   }
                 )
               ]
             else
               []
             end
         end
       end))
  end

  defp duplicate_reference_issues(row, row_field, issue_type, issue_field) do
    row
    |> Orbital.Activity.Timeline.Normalize.list_value(row_field)
    |> Enum.map(fn duplicate_id ->
      Orbital.Activity.Timeline.Integrity.issue(issue_type, %{
        issue_field => duplicate_id
      })
    end)
  end

  defp exclusivity_group_issues(row, rows) do
    case row["exclusivity_group"] || get_in(row, ["activity_context", "exclusivity_group"]) do
      nil ->
        []

      group ->
        rows
        |> Enum.reject(&(&1["activity_id"] == row["activity_id"]))
        |> Enum.filter(
          &((Map.get(&1, "exclusivity_group") ||
               get_in(&1, ["activity_context", "exclusivity_group"])) == group)
        )
        |> Enum.filter(&overlap?(row, &1))
        |> Enum.map(fn other ->
          Orbital.Activity.Timeline.Integrity.issue(
            "exclusivity_group_overlap",
            %{
              "exclusivity_violation_activity_id" => other["activity_id"],
              "exclusivity_violation_timeline_id" => other["timeline_id"],
              "exclusivity_violation_group" => group
            }
          )
        end)
    end
  end

  defp dependency_order_violation?(dependency, row) do
    is_number(dependency["ends_at_s"]) and is_number(row["starts_at_s"]) and
      dependency["ends_at_s"] > row["starts_at_s"]
  end

  defp overlap?(left, right) do
    is_number(left["starts_at_s"]) and is_number(left["ends_at_s"]) and
      is_number(right["starts_at_s"]) and is_number(right["ends_at_s"]) and
      left["starts_at_s"] < right["ends_at_s"] and right["starts_at_s"] < left["ends_at_s"]
  end

  defp issue_ids(issues, field) do
    issues
    |> Enum.map(&Map.get(&1, field))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp issue_value(issues, field) do
    issues
    |> Enum.find_value(&Map.get(&1, field))
  end

  alias Orbital.Artifact.Encoding

  def annotate(rows) do
    duplicate_by_timeline =
      rows
      |> Orbital.Activity.Timeline.Rows.rows_by_timeline_id()
      |> Map.filter(fn {_timeline_id, matches} -> length(matches) > 1 end)

    Enum.map(rows, fn row ->
      case Map.get(duplicate_by_timeline, row["timeline_id"]) do
        nil ->
          row

        matches ->
          annotate_duplicate_timeline_identity_row(row, matches)
      end
    end)
  end

  defp annotate_duplicate_timeline_identity_row(row, matches) do
    activity_ids = Enum.map(matches, & &1["activity_id"])

    row
    |> Map.merge(%{
      "timeline_identity_collision" => true,
      "duplicate_timeline_identity_activity_count" => length(matches),
      "duplicate_timeline_identity_activity_ids" => activity_ids,
      "duplicate_timeline_identity_activities" => matches,
      "superseded_required_operator_action" => row["required_operator_action"],
      "superseded_operator_action_reason" => row["operator_action_reason"],
      "required_operator_action" => "review_duplicate_timeline_identity",
      "operator_action_reason" => "duplicate_timeline_identity_collision"
    })
    |> Encoding.compact_map()
  end
end
