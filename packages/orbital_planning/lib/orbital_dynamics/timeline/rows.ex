defmodule OrbitalDynamics.Timeline.Rows do
  @moduledoc """
  Row-level classification and transition helpers shared by the timeline modules.
  """

  alias Orbital.Artifact.Encoding

  @executed_statuses OrbitalDynamics.Timeline.Model.executed_statuses()
  @command_contact_directions OrbitalDynamics.Timeline.Model.command_contact_directions()
  @protected_approval_statuses OrbitalDynamics.Activity.Lifecycle.protected_approval_statuses(
                                 :string
                               )
  @diff_activity_context_compare_fields OrbitalDynamics.Timeline.Model.diff_activity_context_compare_fields()
  @diff_compare_fields OrbitalDynamics.Timeline.Model.diff_compare_fields()

  @doc false
  def sorted_uniq(values) do
    values
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc false
  def activity_input_to_timeline_row({activity, sequence}) do
    case OrbitalDynamics.Activity.Normalize.activity_input_to_map(activity, sequence) do
      {:ok, activity} ->
        OrbitalDynamics.Activity.Normalize.operational_timeline_row(activity, sequence)

      {:error, row} ->
        row
    end
  end

  @doc false
  def invalid_activity_protection_decision(row) do
    %{
      "activity_id" => row["activity_id"],
      "timeline_id" => row["timeline_id"],
      "status" => row["status"],
      "approval_status" => row["approval_status"],
      "locked" => row["locked"],
      "approved" => false,
      "timeline_identity" => row["timeline_identity"],
      "invalid_activity_input" => true,
      "invalid_activity_input_reason" => row["invalid_activity_input_reason"],
      "protection_decision" => "review_change",
      "protection_category" => "invalid_activity_input",
      "reason" => row["invalid_activity_input_reason"]
    }
    |> Encoding.compact_map()
  end

  @doc false
  def preservation_sensitive_source?(%{"status" => status}) when status in @executed_statuses,
    do: true

  @doc false
  def preservation_sensitive_source?(source) do
    preservation_sensitive_source?(
      source,
      @protected_approval_statuses
    )
  end

  @doc false
  def approval_protected?(source) do
    approval_protected?(
      source,
      @protected_approval_statuses
    )
  end

  @doc false
  def changed_fields(source, replacement) do
    changed_fields(
      source,
      replacement,
      @diff_compare_fields,
      @diff_activity_context_compare_fields
    )
  end

  @doc false
  def review_significant_change?(changed_fields) do
    review_significant_change?(
      changed_fields,
      @diff_compare_fields
    )
  end

  def protected_by_lock_or_approval?(activity),
    do:
      OrbitalDynamics.Activity.Normalize.activity_locked?(activity) or
        OrbitalDynamics.Activity.Normalize.activity_approved?(activity)

  defp preservation_sensitive_source?(source, protected_approval_statuses),
    do: source["locked"] || approval_protected?(source, protected_approval_statuses)

  defp approval_protected?(source, protected_approval_statuses),
    do: source["approval_status"] in protected_approval_statuses

  def list_value(value, key), do: Map.get(value, key) || []

  def duplicate_group_count(groups) do
    groups
    |> Map.values()
    |> Enum.count(&(length(&1) > 1))
  end

  def duplicate_activity_count(groups) do
    groups
    |> Map.values()
    |> Enum.filter(&(length(&1) > 1))
    |> Enum.map(&length/1)
    |> Enum.sum()
  end

  def count_by(rows, field) do
    rows
    |> Enum.map(&Map.get(&1, field))
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
    |> sort_count_map()
  end

  def changed_field_counts(rows) do
    rows
    |> Enum.flat_map(&OrbitalDynamics.Activity.Normalize.list_value(&1, "changed_fields"))
    |> Enum.frequencies()
    |> sort_count_map()
  end

  def transition_counts(rows, field) do
    rows
    |> Enum.map(&get_in(&1, [field, "transition_type"]))
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
    |> sort_count_map()
  end

  def transition_category_counts(rows, field) do
    rows
    |> Enum.map(&get_in(&1, [field, "transition_category"]))
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
    |> sort_count_map()
  end

  def sort_count_map(counts) do
    counts
    |> Enum.sort_by(fn {key, _count} -> key end)
    |> Map.new()
  end

  defp changed_fields(
         source,
         replacement,
         diff_compare_fields,
         activity_context_compare_fields
       ) do
    diff_compare_fields
    |> Enum.filter(
      &(compare_value(source, &1, activity_context_compare_fields) !=
          compare_value(replacement, &1, activity_context_compare_fields))
    )
  end

  defp review_significant_change?(changed_fields, diff_compare_fields) do
    Enum.any?(changed_fields, &(&1 in diff_compare_fields))
  end

  defp compare_value(row, field, activity_context_compare_fields) do
    if field in activity_context_compare_fields do
      case Map.fetch(row, field) do
        {:ok, nil} -> get_in(row, ["activity_context", field])
        {:ok, value} -> value
        :error -> get_in(row, ["activity_context", field])
      end
    else
      Map.get(row, field)
    end
  end

  def normalized_activity_groups(activities, opts) do
    activities
    |> OrbitalDynamics.Activity.Normalize.normalize_activities(opts)
    |> Enum.group_by(& &1["timeline_id"])
  end

  def unique_timeline_activity(groups, timeline_id) do
    case Map.get(groups, timeline_id, []) do
      [activity] -> activity
      _duplicates_or_missing -> nil
    end
  end

  def rows_by_timeline_id(rows) do
    rows
    |> Enum.group_by(& &1["timeline_id"])
    |> Map.new(fn {timeline_id, matches} ->
      {timeline_id, Enum.sort_by(matches, & &1["activity_id"])}
    end)
  end

  def application_timeline_ids(applications, predicate)
      when is_list(applications) do
    applications
    |> Enum.filter(predicate)
    |> Enum.map(& &1["timeline_id"])
    |> sorted_uniq()
  end

  def application_activity_ids(applications, predicate)
      when is_list(applications) do
    applications
    |> Enum.filter(predicate)
    |> Enum.flat_map(&[&1["source_activity_id"], &1["replacement_activity_id"]])
    |> sorted_uniq()
  end

  def timeline_ids_by(rows, key_fun, predicate) when is_list(rows) do
    rows
    |> Enum.filter(predicate)
    |> Enum.reduce(%{}, fn row, grouped ->
      key = key_fun.(row)
      timeline_id = row["timeline_id"]

      if key in [nil, ""] or timeline_id in [nil, ""] do
        grouped
      else
        Map.update(grouped, key, [timeline_id], &[timeline_id | &1])
      end
    end)
    |> Enum.map(fn {key, timeline_ids} ->
      {key, sorted_uniq(timeline_ids)}
    end)
    |> Enum.sort_by(fn {key, _timeline_ids} -> key end)
    |> Map.new()
  end

  def timeline_ids_by_each(rows, values_fun, predicate) when is_list(rows) do
    rows
    |> Enum.filter(predicate)
    |> Enum.reduce(%{}, fn row, grouped ->
      timeline_id = row["timeline_id"]

      if timeline_id in [nil, ""] do
        grouped
      else
        row
        |> values_fun.()
        |> List.wrap()
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.reduce(grouped, fn key, nested ->
          Map.update(nested, key, [timeline_id], &[timeline_id | &1])
        end)
      end
    end)
    |> Enum.map(fn {key, timeline_ids} ->
      {key, sorted_uniq(timeline_ids)}
    end)
    |> Enum.sort_by(fn {key, _timeline_ids} -> key end)
    |> Map.new()
  end

  def contact?(row) do
    row["activity_type"] in ["downlink", "planned_contact", "tracking"] ||
      is_binary(row["ground_station_id"])
  end

  def command?(row, command_health_activity_types, command_contact_directions) do
    row["activity_type"] in command_health_activity_types ||
      row["direction"] in command_contact_directions
  end

  def operational_kind(%{"type" => "command"}), do: "command"
  def operational_kind(%{"type" => "health_check"}), do: "health_check"
  def operational_kind(%{"type" => "observe"}), do: "observation"
  def operational_kind(%{"type" => "impulsive_burn"}), do: "maneuver"
  def operational_kind(%{"type" => "slew"}), do: "attitude"
  def operational_kind(%{"type" => "attitude"}), do: "attitude"
  def operational_kind(%{"type" => "coast"}), do: "coast"

  def operational_kind(%{"direction" => direction})
      when direction in @command_contact_directions,
      do: "command"

  def operational_kind(%{"type" => type})
      when type in ["downlink", "planned_contact", "contact", "tracking"] do
    "contact"
  end

  def operational_kind(%{"ground_station_id" => ground_station_id})
      when is_binary(ground_station_id) and ground_station_id != "" do
    "contact"
  end

  def operational_kind(_activity), do: "activity"

  def has_dependencies?(row) do
    non_empty_list?(row["dependency_activity_ids"]) or
      non_empty_list?(row["dependency_timeline_ids"])
  end

  def has_exclusivity?(row) do
    non_empty_list?(row["exclusive_with_activity_ids"]) or
      non_empty_list?(row["exclusive_with_timeline_ids"])
  end

  defp non_empty_list?(value), do: is_list(value) and value != []
  def approved?(row), do: row["approval_status"] in ["approved", "auto_approvable"]

  def executed?(row, executed_statuses), do: row["status"] in executed_statuses

  def integrity_review?(row), do: row["timeline_integrity_status"] == "review_required"

  def status(activity) do
    activity["schedule_conflict_status"] ||
      get_in(activity, ["metadata", "schedule_conflict_status"])
  end

  def valid?(id, stable_id_validation) when is_binary(id),
    do: stable_id_validation.valid?(id)

  def terminal?(row, terminal_exception_statuses) do
    row["status"] in terminal_exception_statuses or
      row["operator_action_reason"] in [
        "contact_success_false_requires_review",
        "command_success_false_requires_review"
      ] or
      OrbitalDynamics.Timeline.Report.provider_result_failure?(Map.get(row, "contact_result")) or
      OrbitalDynamics.Timeline.Report.provider_result_failure?(Map.get(row, "command_result"))
  end

  @doc false
  def maybe_preserve_transition_application_provenance(row, activity) do
    case Map.get(activity, "transition_application_provenance") do
      %{} = provenance -> Map.put(row, "transition_application_provenance", provenance)
      _other -> row
    end
  end
end
