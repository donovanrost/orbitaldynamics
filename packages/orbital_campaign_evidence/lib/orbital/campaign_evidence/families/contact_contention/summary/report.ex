defmodule Orbital.CampaignEvidence.Families.ContactContention.Summary.Report do
  @moduledoc false
  # Reads one contact contention report: its invalid contact inputs and the
  # (direction, contact id) pairs of its conflict groups.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.Direction
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [numeric_report_count: 2, sorted_string_values: 1]

  # Reads the invalid contact inputs of a contact contention report.

  # The declared count, or else the number of invalid input rows.
  def invalid_input_count(report) do
    case numeric_report_count(report, "invalid_contact_input_count") do
      0 -> report |> rows() |> length()
      count -> count
    end
  end

  # The declared ids together with the ids of the invalid input rows.
  def invalid_input_ids(report) do
    explicit_ids = report |> Map.get("invalid_contact_input_ids") |> List.wrap()

    row_ids =
      report
      |> rows()
      |> Enum.map(&EncodedValue.stringify_keys/1)
      |> Enum.map(
        &ValueEncoding.stable_id_or_nil(&1["contact_id"] || &1["id"] || &1["subject_id"])
      )

    sorted_string_values(explicit_ids ++ row_ids)
  end

  def invalid_input_operator_action_counts(report) do
    report
    |> rows()
    |> Enum.map(&NormalizedToken.value(Map.get(&1, "required_operator_action")))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  defp rows(report), do: Map.get(report, "invalid_contact_inputs", [])

  # Reads the {direction, contact id} pairs out of a contact contention report's
  # conflict groups.

  # Directions that do not route a contact on their own.
  @unrouted_directions [nil, "", "mixed", "contact"]

  def direction_contact_pairs(report) do
    report
    |> Map.get("conflict_groups", [])
    |> Enum.flat_map(&group_pairs/1)
  end

  # The group's source contact candidates, or else each of its contacts in each of its
  # directions.
  defp group_pairs(group) do
    group = EncodedValue.stringify_keys(group)

    group
    |> Map.get("source_contact_candidates", [])
    |> List.wrap()
    |> List.flatten()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> case do
      [] -> fallback_pairs(group)
      contacts -> Enum.map(contacts, &contact_pair(&1, group))
    end
    |> Enum.reject(fn {direction, contact_id} ->
      direction in [nil, ""] or contact_id in [nil, ""]
    end)
    |> Enum.uniq()
  end

  defp fallback_pairs(group) do
    for direction <- group_directions(group), contact_id <- group_contact_ids(group) do
      {direction, contact_id}
    end
  end

  defp group_directions(group) do
    [group["directions"], group["direction"]]
    |> List.flatten()
    |> Enum.map(&Direction.normalize/1)
    |> Enum.reject(&(&1 in @unrouted_directions))
    |> Enum.uniq()
  end

  defp group_contact_ids(group) do
    group
    |> Map.get("contact_ids", [])
    |> List.wrap()
    |> List.flatten()
    |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
  end

  defp contact_pair(contact, group) do
    direction =
      [
        contact["direction"],
        contact["type"],
        get_in(contact, ["activity_context", "direction"]),
        group["direction"]
      ]
      |> Enum.map(&Direction.normalize/1)
      |> Enum.find(&(&1 not in @unrouted_directions))

    contact_id =
      [
        contact["contact_id"],
        contact["id"],
        contact["activity_id"],
        get_in(contact, ["activity_context", "contact_id"]),
        get_in(contact, ["activity_context", "id"])
      ]
      |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
      |> Enum.find(&(&1 not in [nil, ""]))

    {direction, contact_id}
  end
end
