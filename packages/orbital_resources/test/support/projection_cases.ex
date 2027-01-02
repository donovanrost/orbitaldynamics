defmodule Orbital.Resources.ProjectionCases do
  @moduledoc false
  @summary %{
    storage_used_mb: 95,
    storage_capacity_mb: 100,
    battery_capacity_wh: 10,
    battery_energy_used_wh: 9
  }
  @image %{
    type: "observe",
    id: "image",
    starts_at_s: 2,
    estimated_storage_mb: 10,
    estimated_energy_used_wh: 3
  }
  @contact %{
    type: "downlink",
    id: "service",
    starts_at_s: 1,
    estimated_throughput_mb: 30,
    estimated_energy_used_wh: 2,
    actual_data_volume_mb: 0,
    approval_status: "approved"
  }

  # Expected final fill, cumulative loss, used energy and debt. Keep these
  # independent of the recorder, native projection and remaining-charge trace.
  def cases do
    plans = [
      {"none", [], {100, 5, 12, 2}},
      {"allocated", [Map.put(@contact, :allocation_status, "allocated")], {75, 0, 14, 4}},
      {"unspecified", [@contact], {75, 0, 14, 4}},
      {"tentative", [Map.put(@contact, :allocation_status, "tentative")], {100, 5, 12, 2}},
      {"missing_volume", [Map.delete(@contact, :estimated_throughput_mb)], {100, 5, 14, 4}}
    ]

    planned =
      for {name, prior, expected} <- plans, do: {name, [[@image | prior], [@summary]], expected}

    # Replan from a new sample, without replaying a hypothetical contact.
    # 95 + 10 loses 5. Only a confirmed 65 + 10 fits. The 2 Wh cost
    # can be confirmed independently of delivered volume.
    samples = [
      {"zero delivered", %{@summary | battery_energy_used_wh: 11}, {100, 5, 14, 4}},
      {"both confirmed", %{@summary | storage_used_mb: 65, battery_energy_used_wh: 11},
       {75, 0, 14, 4}},
      {"storage only", Map.delete(%{@summary | storage_used_mb: 65}, :battery_energy_used_wh),
       {75, 0, nil, nil}},
      {"energy only", Map.delete(@summary, :storage_used_mb), {nil, nil, 12, 2}},
      {"empty", %{@summary | storage_used_mb: 0, battery_energy_used_wh: 0}, {10, 0, 3, 0}},
      {"initial excess", %{@summary | storage_used_mb: 105}, {100, 15, 12, 2}}
    ]

    confirmed =
      for {name, summary, expected} <- samples, do: {name, [[@image], [summary]], expected}

    # Equal start/end sorts by id. Equal ids preserve input order.
    same = %{@contact | starts_at_s: 2}
    tied = %{@image | id: "service"}
    recovery = %{id: "recover", type: "observe", starts_at_s: 3, estimated_energy_generated_wh: 6}

    planned ++
      confirmed ++
      [
        {"image first", [[@image, same], [@summary]], {70, 5, 14, 4}},
        {"image sorts first", [[same, @image], [@summary]], {70, 5, 14, 4}},
        {"stable image", [[tied, same], [@summary]], {70, 5, 14, 4}},
        {"stable contact", [[same, tied], [@summary]], {75, 0, 14, 4}},
        {"recover", [[recovery, @image, @contact], [@summary]], {75, 0, 8, 0}}
      ]
  end
end
