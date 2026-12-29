defmodule Orbital.Contacts.FrozenContention.TimingMetrics do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  def build(contacts) do
    intervals =
      contacts
      |> Enum.map(fn contact -> {contact["starts_at_s"], contact["ends_at_s"]} end)
      |> Enum.filter(fn {starts_at_s, ends_at_s} ->
        is_number(starts_at_s) and is_number(ends_at_s) and starts_at_s < ends_at_s
      end)

    %{
      "contention_window_s" => contention_window_s(intervals),
      "total_contact_duration_s" => total_contact_duration_s(intervals),
      "overlap_duration_s" => overlap_duration_s(intervals),
      "max_concurrent_contacts" => max_concurrent_contacts(intervals),
      "overlap_contact_pair_count" => overlap_contact_pair_count(intervals)
    }
    |> Encoding.compact_map()
  end

  defp contention_window_s([]), do: nil

  defp contention_window_s(intervals) do
    starts_at_s =
      intervals |> Enum.map(fn {starts_at_s, _ends_at_s} -> starts_at_s end) |> Enum.min()

    ends_at_s = intervals |> Enum.map(fn {_starts_at_s, ends_at_s} -> ends_at_s end) |> Enum.max()

    ends_at_s - starts_at_s
  end

  defp total_contact_duration_s(intervals) do
    Enum.reduce(intervals, 0.0, fn {starts_at_s, ends_at_s}, total ->
      total + ends_at_s - starts_at_s
    end)
  end

  defp overlap_duration_s(intervals) do
    intervals
    |> interval_events()
    |> Enum.reduce({nil, 0, 0.0}, fn {time_s, delta}, {previous_time_s, active_count, total} ->
      total =
        if is_number(previous_time_s) and active_count > 1 do
          total + time_s - previous_time_s
        else
          total
        end

      {time_s, active_count + delta, total}
    end)
    |> elem(2)
  end

  defp max_concurrent_contacts(intervals) do
    intervals
    |> interval_events()
    |> Enum.reduce({0, 0}, fn {_time_s, delta}, {active_count, maximum} ->
      active_count = active_count + delta
      {active_count, max(maximum, active_count)}
    end)
    |> elem(1)
  end

  defp interval_events(intervals) do
    intervals
    |> Enum.flat_map(fn {starts_at_s, ends_at_s} -> [{starts_at_s, 1}, {ends_at_s, -1}] end)
    |> Enum.group_by(fn {time_s, _delta} -> time_s end, fn {_time_s, delta} -> delta end)
    |> Enum.map(fn {time_s, deltas} -> {time_s, Enum.sum(deltas)} end)
    |> Enum.sort_by(fn {time_s, _delta} -> time_s end)
  end

  defp overlap_contact_pair_count(intervals) do
    intervals
    |> Enum.with_index()
    |> Enum.flat_map(fn {{starts_at_s, ends_at_s}, index} ->
      intervals
      |> Enum.with_index()
      |> Enum.filter(fn {{other_starts_at_s, other_ends_at_s}, other_index} ->
        index < other_index and starts_at_s < other_ends_at_s and other_starts_at_s < ends_at_s
      end)
    end)
    |> length()
  end
end

defmodule Orbital.Contacts.FrozenContention do
  @moduledoc false
  alias Orbital.Contacts.ContactIdentity, as: Identity
  alias __MODULE__.TimingMetrics

  # Original sweep and pairwise metrics over normalized, valid inputs.
  def groups(rows) do
    for {scope, key} <- [
          {"station", & &1["ground_station_id"]},
          {"spacecraft", &Identity.spacecraft_id/1}
        ],
        {resource, contacts} <- Enum.group_by(rows, key),
        resource != nil,
        {group, index} <-
          contacts
          |> Enum.sort_by(&Identity.sort_key/1)
          |> interval_contention_groups()
          |> Enum.reject(
            &(scope == "spacecraft" and
                length(Identity.group_ground_station_ids(&1.contacts)) <= 1)
          )
          |> Enum.with_index(1) do
      members = Enum.sort_by(group.contacts, &Identity.sort_key/1)

      {"#{scope}:#{resource}:contention:#{index}", members, duplicates(members),
       TimingMetrics.build(members)}
    end
    |> Enum.sort()
  end

  def duplicates(rows) do
    rows
    |> Enum.frequencies_by(&Identity.contact_id/1)
    |> Enum.filter(&(elem(&1, 1) > 1))
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
  end

  defp interval_contention_groups(contacts) do
    contacts
    |> Enum.reduce([], &add_contact_to_contention_groups/2)
    |> Enum.reverse()
    |> Enum.filter(&(length(&1.contacts) > 1))
  end

  defp add_contact_to_contention_groups(contact, []) do
    [%{latest_end_s: contact["ends_at_s"], contacts: [contact]}]
  end

  defp add_contact_to_contention_groups(contact, [current | rest]) do
    if intervals_overlap?(contact["starts_at_s"], contact["ends_at_s"], current.latest_end_s) do
      [
        %{
          current
          | latest_end_s: max(current.latest_end_s, contact["ends_at_s"]),
            contacts: [contact | current.contacts]
        }
        | rest
      ]
    else
      [%{latest_end_s: contact["ends_at_s"], contacts: [contact]}, current | rest]
    end
  end

  defp intervals_overlap?(starts_at_s, ends_at_s, latest_end_s) do
    is_number(starts_at_s) and is_number(ends_at_s) and is_number(latest_end_s) and
      starts_at_s < latest_end_s
  end

  # Generated rows use explicit priorities, normalized directions and matched reservations.
  def resolve(rows, rule, ties, overrides) do
    Enum.sort_by(rows, fn row ->
      id = Identity.contact_id(row)
      command = if Identity.direction(row) in ["command", "uplink"], do: 1.0, else: 0.0
      held = if row["station_reservation_match_status"] == "matched", do: 1.0
      priority = overrides[id] || row["priority"] || held || command
      score = -(row["score"] || 0.0)
      start = row["starts_at_s"]

      primary =
        case rule do
          "highest_score_earliest_start" -> [score]
          "earliest_start_highest_score" -> [start, score]
          "highest_priority_highest_score" -> [-priority, score]
          "highest_priority_earliest_start" -> [-priority, start, score]
        end

      fields = %{
        "starts_at_s" => start,
        "ends_at_s" => row["ends_at_s"],
        "score" => score,
        "priority" => -priority,
        "policy_contact_priority" => -(overrides[id] || 0.0),
        "command_contact_priority" => -command,
        "station_reservation_priority" => -(held || 0.0),
        "id" => id,
        "contact_id" => id
      }

      primary ++ Enum.map(ties, &Map.fetch!(fields, &1)) ++ [Identity.sort_key(row)]
    end)
  end
end
