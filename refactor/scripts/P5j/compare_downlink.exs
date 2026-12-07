# P5j: structured old-vs-new comparison for ConstraintDownlinkShortfallPressureEvents (the generic
# fuzzer in compare_old_new.exs rarely reaches a pressing row for it).
ref = System.get_env("P5J_REF", "HEAD")
path = "lib/orbital/replanning_evidence/constraint_downlink_shortfall_pressure_events.ex"
{src, 0} = System.cmd("git", ["show", "#{ref}:packages/orbital_replanning_evidence/#{path}"])
Code.compiler_options(ignore_module_conflict: true)

[{old, _}] =
  Code.compile_string(
    String.replace(src, "defmodule Orbital", "defmodule Old.Orbital", global: false)
  )

new = Orbital.ReplanningEvidence.ConstraintDownlinkShortfallPressureEvents
:rand.seed(:exsss, {1, 2, 3})

short =
  ~w(selected_downlink_shortfall_mb downlink_shortfall_mb actual_downlink_shortfall_mb selected_data_volume_shortfall_mb data_volume_shortfall_mb actual_data_volume_shortfall_mb missing_data_volume_mb required_data_volume_gap_mb)

other =
  ~w(planned_downlink_mb selected_downlink_mb actual_downlink_mb planned_data_volume_mb required_downlink_mb target_downlink_mb min_downlink_mb required_volume_mb downlink_demand_source downlink_demand_sources downlink_completion_source starts_at_s start_s window_starts_at_s ends_at_s required_contacts planned_contact_count ground_station_id station_id)

keys = short ++ other
val = fn -> Enum.random([nil, 0, 0.0, 1.5, 3, -2, "x", "gs_1", ["a", "b"], "4.5"]) end
map = fn -> for k <- Enum.take_random(keys, :rand.uniform(6)), into: %{}, do: {k, val.()} end

ctx = fn ->
  Enum.random([
    %{},
    map.(),
    Map.put(map.(), "throughput_model", map.()),
    %{"activity_context" => map.()}
  ])
end

metrics = [
  "downlink_shortfall_mb",
  "missing_data_volume_mb",
  "max_selected_downlink_shortfall_mb",
  "other"
]

{mism, ne} =
  Enum.reduce(1..6000, {0, 0}, fn _, {m, n} ->
    row =
      map.()
      |> Map.merge(%{
        "metric" => Enum.random(metrics),
        "status" => "violated",
        "value" => Enum.random([nil, 2.0, 0, 1])
      })
      |> Map.merge(%{
        "throughput_model" => ctx.(),
        "activity_context" => ctx.(),
        "source_contact" => ctx.()
      })
      |> then(fn r ->
        if :rand.uniform() < 0.7, do: Map.put(r, "ground_station_id", "gs_1"), else: r
      end)

    a =
      try do
        old.events(row, "p")
      rescue
        e -> {:raised, e.__struct__}
      end

    b =
      try do
        new.events(row, "p")
      rescue
        e -> {:raised, e.__struct__}
      end

    {m + if(a == b, do: 0, else: 1), n + if(is_list(a) and a != [], do: 1, else: 0)}
  end)

IO.puts("downlink shortfall: mismatches #{mism}, non-empty #{ne}/6000")
