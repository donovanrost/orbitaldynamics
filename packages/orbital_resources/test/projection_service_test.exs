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
end
