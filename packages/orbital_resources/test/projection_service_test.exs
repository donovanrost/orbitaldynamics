defmodule Orbital.Resources.ProjectionServiceTest do
  use ExUnit.Case, async: true
  alias Orbital.Resources.ResourceProjection

  test "planned relief depends on the contact, even with zero actual delivery" do
    summary = %{
      storage_used_mb: 95,
      storage_capacity_mb: 100,
      battery_capacity_wh: 10,
      battery_energy_used_wh: 9
    }

    observation = %{
      type: "observe",
      id: "image",
      starts_at_s: 2,
      estimated_storage_mb: 10,
      estimated_energy_used_wh: 3
    }

    for line <- File.stream!("test/fixtures/projection.txt"),
        not String.starts_with?(line, "#") do
      [status | quantities] = String.split(line)
      [mb, fill, loss, energy] = Enum.map(quantities, &String.to_integer/1)

      contact = %{
        type: "downlink",
        id: "service",
        starts_at_s: 1,
        estimated_throughput_mb: mb,
        estimated_energy_used_wh: 2,
        actual_data_volume_mb: 0
      }

      prior =
        case status do
          "none" -> []
          "unspecified" -> [contact]
          "missing_volume" -> [Map.delete(contact, :estimated_throughput_mb)]
          allocation -> [Map.put(contact, :allocation_status, allocation)]
        end

      [row] = ResourceProjection.report([observation | prior], [summary])["projected_resources"]
      assert row["projected_storage_used_mb"] === fill * 1.0
      assert row["projected_storage_overflow_mb"] === loss * 1.0
      assert row["projected_battery_energy_used_wh"] === energy * 1.0
    end
  end

  test "confirmed samples, plan ordering and debt are independent of expected service" do
    for {name, [activities, [summary]], expected} <- Orbital.Resources.ProjectionCases.cases() do
      [row] = ResourceProjection.report(activities, [summary])["projected_resources"]

      actual =
        {row["projected_storage_used_mb"], row["projected_storage_overflow_mb"],
         row["projected_battery_energy_used_wh"], row["projected_battery_overuse_wh"]}

      assert actual == expected, "#{name}: #{inspect(actual)} expected #{inspect(expected)}"
      assert row["starting_storage_used_mb"] == summary[:storage_used_mb]
      assert row["starting_battery_energy_used_wh"] == summary[:battery_energy_used_wh]
      if is_nil(summary[:storage_used_mb]), do: assert(is_nil(row["projected_storage_margin"]))

      if is_nil(summary[:battery_energy_used_wh]),
        do: assert(is_nil(row["projected_battery_state_of_charge"]))

      if name == "recover" do
        [_, image, _] = row["activity_resource_flow"]
        assert image["battery_energy_used_after_wh"] == 14
        assert image["battery_state_of_charge_after"] == 0
        assert row["projected_battery_state_of_charge"] == 0.2
      end
    end
  end

  test "sample time stays with trace evidence outside the projection" do
    summary = %{
      spacecraft_id: "sat",
      storage_used_mb: 65,
      storage_capacity_mb: 100,
      battery_capacity_wh: 10,
      battery_energy_used_wh: 9
    }

    # Trace accepts an epoch. The same quantities at 357 and 359 seconds
    # have different ages at 360, but projection receives no freshness input.
    # Identical report inputs document the missing interface. Only the
    # separate shadow channel tests exercise freshness enforcement.
    samples =
      for at <- [357.0, 359.0] do
        trace = Orbital.Resources.ResourceStateTrace.trace([], summary, as_of_s: at)
        {trace["initial_state"]["at_s"], ResourceProjection.report([], [summary])}
      end

    assert [{357.0, old}, {359.0, fresh}] = samples
    assert old === fresh
  end

  test "the remaining-charge trace clips depletion before a later recharge" do
    rows =
      for {at, used, generated} <- [{1, 2, 0}, {2, 3, 0}, {3, 0, 6}] do
        %{
          id: "step-#{at}",
          type: "observe",
          start_s: at - 1,
          end_s: at,
          resource_effects: %{
            energy_consumed_wh: used,
            energy_generated_wh: generated,
            data_stored_mb: 0,
            data_removed_mb: 0
          }
        }
      end

    trace =
      Orbital.Resources.ResourceStateTrace.trace(rows, %{
        spacecraft_id: "sat",
        storage_capacity_mb: 100,
        storage_used_mb: 95,
        battery_capacity_wh: 10,
        battery_energy_used_wh: 9
      })

    # 1 Wh remaining clips to zero, then gains 6. Planning carries 4 Wh
    # debt into the same recharge and ends with only 2 Wh available.
    assert trace["final_state"]["battery_energy_remaining_wh"] == 6
  end
end
