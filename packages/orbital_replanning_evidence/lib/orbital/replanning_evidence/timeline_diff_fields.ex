defmodule Orbital.ReplanningEvidence.TimelineDiffFields do
  @moduledoc """
  Shared field readers for timeline-diff rows: first-present value lookups, activity identity, and status-transition fields.
  """

  alias Orbital.Artifact.Encoding

  alias Orbital.{
    ReplanningEvidence.RepairRealizedState,
    CampaignEvidence.ScalarValues,
    CampaignEvidence.ObjectivePressure.ScoreTermIdentifiers
  }

  def match_status(planned, realized)
      when planned in [nil, ""] and realized in [nil, ""],
      do: nil

  def match_status(planned, _realized) when planned in [nil, ""],
    do: "realized_only"

  def match_status(_planned, realized) when realized in [nil, ""],
    do: "planned_only"

  def match_status(value, value), do: "matched"
  def match_status(_planned, _realized), do: "mismatch"

  def first_boolean(row, fields) do
    fields
    |> Enum.map(&field_value(row, &1))
    |> Enum.map(&ScalarValues.json_boolean_value(&1))
    |> Enum.find(&is_boolean/1)
  end

  def first_number(row, fields) do
    fields
    |> Enum.map(&field_value(row, &1))
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  def first_string(row, fields) do
    fields
    |> Enum.map(&field_value(row, &1))
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.find(&(is_binary(&1) and &1 != ""))
  end

  def first_stable_id(row, fields) do
    fields
    |> Enum.map(&field_value(row, &1))
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  def field_value(row, path) when is_list(path), do: get_in(row, path)
  def field_value(row, field), do: row[field]

  def replacement_evidence(row) do
    row_context = Encoding.stringify_keys(row)

    replacement_context =
      Encoding.stringify_keys(row["replacement_activity_context"] || %{})

    Map.merge(row_context, replacement_context)
    |> put_replacement_status(row_context)
  end

  def scenario_id(row) do
    row["scenario_id"] ||
      get_in(row, ["replacement_activity_context", "scenario_id"]) ||
      get_in(row, ["source_activity_context", "scenario_id"])
  end

  def ground_station_id(row) do
    replacement_context = Map.get(row, "replacement_activity_context", %{})
    source_context = Map.get(row, "source_activity_context", %{})

    [
      row["replacement_ground_station_id"],
      row["source_ground_station_id"],
      ScoreTermIdentifiers.entity_id(row["replacement_ground_station"], [
        "ground_station_id",
        "station_id",
        "id"
      ]),
      ScoreTermIdentifiers.entity_id(row["source_ground_station"], [
        "ground_station_id",
        "station_id",
        "id"
      ]),
      get_in(row, ["replacement_activity_context", "ground_station_id"]),
      get_in(row, ["replacement_activity_context", "station_id"]),
      get_in(row, ["source_activity_context", "ground_station_id"]),
      get_in(row, ["source_activity_context", "station_id"]),
      ScoreTermIdentifiers.entity_id(replacement_context["ground_station"], [
        "ground_station_id",
        "station_id",
        "id"
      ]),
      ScoreTermIdentifiers.entity_id(replacement_context["station"], [
        "ground_station_id",
        "station_id",
        "id"
      ]),
      ScoreTermIdentifiers.entity_id(source_context["ground_station"], [
        "ground_station_id",
        "station_id",
        "id"
      ]),
      ScoreTermIdentifiers.entity_id(source_context["station"], [
        "ground_station_id",
        "station_id",
        "id"
      ])
    ]
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  def window_start_s(row) do
    [
      row["replacement_starts_at_s"],
      row["starts_at_s"],
      get_in(row, ["replacement_activity_context", "starts_at_s"]),
      get_in(row, ["replacement_activity_context", "start_s"]),
      row["source_starts_at_s"],
      get_in(row, ["source_activity_context", "starts_at_s"]),
      get_in(row, ["source_activity_context", "start_s"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  def window_end_s(row) do
    [
      row["replacement_ends_at_s"],
      row["ends_at_s"],
      get_in(row, ["replacement_activity_context", "ends_at_s"]),
      get_in(row, ["replacement_activity_context", "end_s"]),
      row["source_ends_at_s"],
      get_in(row, ["source_activity_context", "ends_at_s"]),
      get_in(row, ["source_activity_context", "end_s"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  def required_contacts(row) do
    [
      row["required_contacts"],
      row["replacement_required_contacts"],
      get_in(row, ["replacement_activity_context", "required_contacts"]),
      get_in(row, ["replacement_activity_context", "required_contact_count"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) -> value
      _value -> 1
    end
  end

  def planned_contacts(row) do
    [
      row["planned_contacts"],
      row["replacement_planned_contacts"],
      get_in(row, ["replacement_activity_context", "planned_contacts"]),
      get_in(row, ["replacement_activity_context", "planned_contact_count"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) -> value
      _value -> 0
    end
  end

  def changed_source_activity_ids(row) do
    [
      row["source_activity_id"],
      row["replacement_activity_id"],
      get_in(row, ["source_activity_context", "activity_id"]),
      get_in(row, ["replacement_activity_context", "activity_id"])
    ]
    |> stable_ids()
  end

  def source_activity_ids(row) do
    [
      row["source_activity_id"],
      get_in(row, ["source_activity_context", "activity_id"]),
      get_in(row, ["source_timeline_identity", "activity_id"])
    ]
    |> stable_ids()
  end

  @doc """
  The row fields every event of a changed timeline-diff activity carries: its source and
  replacement activity ids, timeline, diff status, changed fields, operator action and the
  status transition.
  """
  def changed_event_context(row) do
    %{
      "source_activity_id" => row["source_activity_id"],
      "replacement_activity_id" => row["replacement_activity_id"],
      "source_activity_ids" => changed_source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "changed_fields" => row["changed_fields"],
      "required_operator_action" => row["required_operator_action"],
      "status_transition" => status_transition(row),
      "transition_type" => transition_field(row, "transition_type"),
      "transition_category" => transition_field(row, "transition_category"),
      "transition_reason" => transition_reason(row),
      "requires_operator_review" => transition_field(row, "requires_operator_review")
    }
  end

  @doc "The row fields every event of a removed timeline-diff activity carries."
  def removed_event_context(row) do
    %{
      "source_activity_id" => row["source_activity_id"],
      "source_activity_ids" => source_activity_ids(row),
      "timeline_id" => row["timeline_id"],
      "diff_status" => row["diff_status"],
      "required_operator_action" => row["required_operator_action"]
    }
  end

  def trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  defp stable_ids(values) do
    values
    |> Enum.filter(&ScalarValues.stable_id_string?(&1))
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp put_replacement_status(evidence, row_context) do
    cond do
      is_binary(evidence["status"]) and evidence["status"] != "" ->
        evidence

      is_binary(row_context["replacement_status"]) and row_context["replacement_status"] != "" ->
        Map.put(evidence, "status", row_context["replacement_status"])

      is_binary(get_in(row_context, ["status_transition", "to"])) and
          get_in(row_context, ["status_transition", "to"]) != "" ->
        Map.put(evidence, "status", get_in(row_context, ["status_transition", "to"]))

      true ->
        evidence
    end
  end

  @realized_statuses ~w(completed executed partial missed failed canceled cancelled rejected delayed)

  def realized_status(row) do
    [
      row["replacement_realized_status"],
      get_in(row, ["replacement_activity_context", "realized_status"]),
      row["realized_status"],
      row["replacement_status"],
      get_in(row, ["replacement_activity_context", "status"]),
      get_in(row, ["status_transition", "to"]),
      row["status"]
    ]
    |> Enum.map(&RepairRealizedState.normalize_status_value(&1))
    |> Enum.find(&(&1 in @realized_statuses))
  end

  def status_transition(row) do
    case row["status_transition"] do
      %{} = transition -> Encoding.stringify_keys(transition)
      _transition -> nil
    end
  end

  def transition_field(row, field) do
    row[field] || get_in(row, ["status_transition", field])
  end

  def transition_reason(row) do
    transition_field(row, "transition_reason") ||
      transition_field(row, "reason")
  end
end
