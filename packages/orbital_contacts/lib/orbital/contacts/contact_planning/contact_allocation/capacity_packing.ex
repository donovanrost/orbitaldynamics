defmodule Orbital.Contacts.ContactPlanning.ContactAllocation.CapacityPacking do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  def default_required_fraction(opts) do
    value =
      Keyword.get(opts, :default_required_capacity_fraction) ||
        get_in(Keyword.get(opts, :capacity_policy, %{}), ["default_required_capacity_fraction"]) ||
        get_in(Keyword.get(opts, :capacity_policy, %{}), [:default_required_capacity_fraction]) ||
        get_in(Keyword.get(opts, :policy, %{}), ["default_required_capacity_fraction"]) ||
        get_in(Keyword.get(opts, :policy, %{}), [:default_required_capacity_fraction])

    case Encoding.numeric_or_nil(value) do
      nil ->
        nil

      value when value > 0.0 and value <= 1.0 ->
        value

      _value ->
        raise ArgumentError, "default_required_capacity_fraction must be in the interval (0, 1]"
    end
  end

  alias __MODULE__.Native

  @retained "selected_by_contention_resolution"
  @promoted "selected_by_reduced_station_capacity_pack"
  @limited "deferred_by_reduced_station_capacity_pack"

  def apply(rows, default) do
    groups =
      rows
      |> Enum.filter(&pack_row?/1)
      |> Enum.group_by(& &1["contention_group_id"])
      |> Map.to_list()

    case groups do
      [] ->
        {rows, []}

      _ ->
        results = Native.pack(Enum.map(groups, &prepare/1), as_float(default))

        {reports, decisions} =
          Enum.zip(groups, results)
          |> Enum.map_reduce(%{}, fn {{id, members}, result}, acc ->
            annotate(id, members, result, default, acc)
          end)

        # Invalid rows can share an ID with a valid candidate. Apply by ID
        # across the original list, including rows skipped during preparation.
        packed =
          Enum.map(rows, fn row ->
            case Map.get(decisions, row["contact_id"]) do
              nil -> row
              decision -> apply_decision(row, decision)
            end
          end)

        {packed, reports}
    end
  end

  defp pack_row?(%{
         "contention_group_id" => group_id,
         "capacity_fraction" => capacity_fraction,
         "source_contention_recommendation" => %{"resource_scope" => "ground_station"}
       })
       when is_binary(group_id) and is_number(capacity_fraction) and capacity_fraction > 0.0 and
              capacity_fraction < 1.0,
       do: true

  defp pack_row?(_row), do: false

  defp prepare({_id, [first | _] = rows}) do
    recommendation = first["source_contention_recommendation"]
    selected = recommendation["selected_contact_id"] |> List.wrap() |> Enum.reject(&is_nil/1)

    members =
      Enum.map(rows, fn row ->
        {row["contact_id"], row["capacity_fraction"], as_float(row["required_capacity_fraction"])}
      end)

    {members, selected, Map.get(recommendation, "deferred_contact_ids", [])}
  end

  defp as_float(value) when is_number(value), do: value * 1.0
  defp as_float(_), do: nil

  defp annotate(
         id,
         rows,
         {capacity, used, unused, requirements, kept, packed, limited},
         default,
         decisions
       ) do
    ids = Enum.map(rows, & &1["contact_id"])
    positions = List.to_tuple(ids)
    resolve = fn indexes -> Enum.map(indexes, &elem(positions, &1)) end
    selected = resolve.(kept)
    promoted = resolve.(packed)
    deferred = resolve.(limited)
    winner = List.first(selected) || List.first(promoted)

    statuses =
      for {contacts, status} <- [
            {selected, @retained},
            {promoted, @promoted},
            {deferred, @limited}
          ],
          contact <- contacts,
          into: %{},
          do: {contact, status}

    {evidence, decisions} =
      Enum.zip(rows, requirements)
      |> Enum.map_reduce(decisions, fn {row, requirement}, acc ->
        contact = row["contact_id"]
        status = statuses[contact]
        {demand, source} = demand_context(row, requirement, default)
        {allocation, reason} = outcome(row, status)

        evidence =
          %{
            "contact_id" => contact,
            "allocation_status" => allocation,
            "allocation_reason" => reason,
            "capacity_pack_status" => status,
            "required_capacity_fraction" => demand,
            "required_capacity_fraction_source" => source
          }
          |> Encoding.compact_map()

        if status do
          decision = %{
            "capacity_pack_group_id" => id,
            "capacity_pack_status" => status,
            "capacity_pack_capacity_fraction" => capacity,
            "capacity_pack_used_fraction" => used,
            "required_capacity_fraction" => demand,
            "required_capacity_fraction_source" => source
          }

          decision =
            if status == @limited and winner != nil,
              do: Map.put(decision, "selected_contact_id", winner),
              else: decision

          {evidence, Map.put(acc, contact, decision)}
        else
          {evidence, acc}
        end
      end)

    report =
      %{
        "contention_group_id" => id,
        "ground_station_id" => Enum.find_value(rows, & &1["ground_station_id"]),
        "capacity_fraction" => capacity,
        "used_capacity_fraction" => used,
        "unused_capacity_fraction" => unused,
        "input_contact_ids" => ids,
        "selected_contact_ids" => selected,
        "capacity_packed_contact_ids" => promoted,
        "deferred_contact_ids" => deferred,
        "capacity_requirement_rows" => evidence,
        "default_required_capacity_fraction" => default,
        "pack_status" => if(deferred == [], do: "all_fit", else: "capacity_limited"),
        "source_contention_recommendation" => hd(rows)["source_contention_recommendation"]
      }
      |> Encoding.compact_map()

    {report, decisions}
  end

  defp demand_context(row, {_, :explicit}, _) do
    source = row["required_capacity_fraction_source"]

    {row["required_capacity_fraction"],
     if(is_binary(source), do: source, else: "contact_required_capacity_fraction")}
  end

  defp demand_context(_, {_, :policy}, default), do: {default, "default_reduced_capacity_policy"}
  defp demand_context(_, {value, :station}, _), do: {value, "station_capacity_fraction_fallback"}

  defp outcome(%{"allocation_status" => "deferred"}, @promoted), do: {"allocated", @promoted}
  defp outcome(%{"allocation_status" => "allocated"}, @limited), do: {"deferred", @limited}
  defp outcome(row, _), do: {row["allocation_status"], row["allocation_reason"]}

  defp apply_decision(row, decision) do
    {status, reason} = outcome(row, decision["capacity_pack_status"])

    row =
      if status == row["allocation_status"] do
        row
      else
        row =
          Map.merge(row, %{
            "allocation_status" => status,
            "allocation_reason" => reason,
            "selected" => status == "allocated",
            "review_status" => "operator_review_required"
          })

        if status == "allocated",
          do: Map.put(row, "selected_contact_id", row["contact_id"]),
          else: row
      end

    Map.merge(row, decision)
  end
end
