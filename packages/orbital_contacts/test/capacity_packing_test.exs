defmodule Orbital.Contacts.CapacityPackingTest do
  use ExUnit.Case, async: true
  alias Orbital.Contacts.CapacityCase
  alias Orbital.Contacts.ContactPlanning.ContactAllocation
  alias ContactAllocation.{CapacityPacking, FrozenPacking}

  defp ids("-"), do: []
  defp ids(value), do: String.split(value, ",")
  defp number("-"), do: nil
  defp number(value), do: String.to_float(value)

  defp row(group, id, cap, demand, selected, deferred) do
    %{
      "contact_id" => id,
      "ground_station_id" => "station",
      "contention_group_id" => group,
      "capacity_fraction" => cap,
      "required_capacity_fraction" => demand,
      "allocation_status" => if(id == selected, do: "allocated", else: "deferred"),
      "source_contention_recommendation" => %{
        "resource_scope" => "ground_station",
        "selected_contact_id" => selected,
        "deferred_contact_ids" => deferred
      }
    }
  end

  defp compare(rows, default) do
    actual = CapacityPacking.apply(rows, default)
    expected = FrozenPacking.apply(rows, default)
    assert actual === expected

    assert :erlang.term_to_binary(actual, [:deterministic]) ==
             :erlang.term_to_binary(expected, [:deterministic])

    actual
  end

  test "hand-calculated groups in recommendation order" do
    for line <- File.stream!("test/fixtures/capacity.txt"), not String.starts_with?(line, "#") do
      [name, default, members, selected, deferred, kept, packed, limited, cap, used, unused] =
        String.split(line)

      rows =
        for member <- ids(members) do
          [id, capacity, demand] = String.split(member, ":")

          row(
            name,
            id,
            number(capacity),
            number(demand),
            List.first(ids(selected)),
            ids(deferred)
          )
        end

      {_, [group]} = compare(rows, number(default))
      assert group["selected_contact_ids"] == ids(kept)
      assert group["capacity_packed_contact_ids"] == ids(packed)
      assert group["deferred_contact_ids"] == ids(limited)
      assert group["capacity_fraction"] === number(cap)
      assert group["used_capacity_fraction"] === number(used)
      assert group["unused_capacity_fraction"] === number(unused)
    end
  end

  test "skips ineligible rows but maps final decisions globally by ID" do
    a =
      row("g", "a", 0.5, 0, "a", ["b"])
      |> Map.put("required_capacity_fraction_source", "activity_context")

    b = row("g", "b", 0.5, nil, "a", ["b"])
    blocked = %{"contact_id" => "a", "allocation_status" => "blocked"}

    skipped = [
      row("g", "c", 1.0, nil, nil, []),
      Map.delete(b, "contention_group_id") |> Map.put("contact_id", "d"),
      put_in(a, ["source_contention_recommendation", "resource_scope"], "spacecraft")
      |> Map.put("contact_id", "e")
    ]

    {[first, second, last | rest], [group]} = compare([blocked, b, a | skipped], 0.25)
    assert rest === skipped
    assert first["allocation_status"] == "blocked"
    assert first["capacity_pack_status"] == "selected_by_contention_resolution"
    assert last["required_capacity_fraction"] === 0
    assert last["required_capacity_fraction_source"] == "activity_context"
    assert second["required_capacity_fraction_source"] == "default_reduced_capacity_policy"
    assert group["input_contact_ids"] == ["b", "a"]
  end

  test "seeded groups retain map enumeration and original rows" do
    :rand.seed(:exsss, {35, 71, 19})

    rows =
      for i <- 1..70 do
        ids = for j <- 1..:rand.uniform(9), do: "#{i}_#{j}"
        [selected | deferred] = Enum.shuffle(ids)

        for id <- ids do
          row(
            to_string(i),
            id,
            :rand.uniform(9) / 10,
            Enum.random([nil, 0, 0.1, 0.3, 0.6, 1]),
            selected,
            deferred
          )
        end
      end
      |> List.flatten()
      |> Enum.shuffle()

    for default <- [nil, 0.2], do: compare(rows, default)
  end

  test "two calendars and equal-score competitors through allocation" do
    {contacts, network} = CapacityCase.ground(2)
    report = ContactAllocation.report(Enum.reverse(contacts), network)
    groups = report["reduced_capacity_pack_groups"]
    assert length(groups) == 2
    {_, reference} = FrozenPacking.apply(report["rows"], nil)
    assert groups === reference

    for group <- groups do
      station = group["ground_station_id"]
      assert group["selected_contact_ids"] == ["#{station}_primary"]
      assert group["capacity_packed_contact_ids"] == ["#{station}_secondary"]
      assert group["deferred_contact_ids"] == ["#{station}_overflow"]
    end

    assert_raise ArgumentError, fn ->
      ContactAllocation.report(contacts, network, default_required_capacity_fraction: 0)
    end
  end

  test "public validation precedes contention and keeps invalid rows blocked" do
    {[first | rest], network} = CapacityCase.ground(1)
    duplicate = ContactAllocation.report([first, first | rest], network)

    assert Enum.count(duplicate["rows"], &(&1["allocation_reason"] == "duplicate_contact_id")) ==
             2

    invalid = %{first | required_capacity_fraction: -0.25}
    report = ContactAllocation.report([invalid, first | rest], network)
    blocked = Enum.find(report["rows"], &(&1["allocation_status"] == "blocked"))
    assert blocked["allocation_reason"] == "invalid_required_capacity_fraction"
    assert blocked["capacity_pack_status"] == "selected_by_contention_resolution"
    assert blocked["required_capacity_fraction"] == 0.25
  end

  test "rejects malformed batches and repeated attempts on either scheduler" do
    valid = {[{"a", 0.5, 0.25}], ["a"], []}

    for bad <- [
          {[], [], []},
          {[{"a", 0.5, 0.25}], ["a"], ["a"]},
          {[{"a", 0.5, 0.25}, {"a", 0.5, 0.25}], [], []},
          {[{"a", 0.0, nil}], [], []},
          {[{"a", 0.5, :invalid}], [], []}
        ],
        batch <- [[bad], [valid, bad]] do
      assert_raise ArgumentError, fn -> CapacityPacking.Native.pack(batch, nil) end
    end

    long_id = String.duplicate("x", 129)
    compare([row("g", long_id, 0.5, nil, long_id, [])], nil)
  end
end
