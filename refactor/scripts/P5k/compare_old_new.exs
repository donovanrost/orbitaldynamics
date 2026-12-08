# P5k: old-vs-new comparison on dense pressing rows. Loads the pre-conversion source of the given
# modules (git ref P5K_REF, default 309e2d77b) under an Old. prefix and compares the public
# functions on rows built to press every event kind.
# usage (from packages/orbital_replanning_evidence): mix run ../../refactor/scripts/P5k/compare_old_new.exs <module file basename>...
ref = System.get_env("P5K_REF", "309e2d77b")
:rand.seed(:exsss, {1, 2, 3})
pick = &Enum.random/1

row = fn i ->
  base = %{
    "activity_id" => pick.(["a#{i}", nil]),
    "id" => pick.(["id#{i}", nil, ""]),
    "ground_station_id" => pick.(["s1", nil]),
    "station_id" => pick.(["s2", nil]),
    "target_id" => pick.(["t1", nil]),
    "timeline_id" => pick.(["tl#{i}", nil]),
    "scenario_id" => pick.(["sc", nil]),
    "contact_success_factor" => pick.([0.2, 0.9, 1.0, nil, "0.4"]),
    "observation_success_factor" => pick.([0.2, 0.9, 1.0, nil]),
    "command_success_factor" => pick.([0.2, 1.0, nil]),
    "maneuver_success_factor" => pick.([0.2, 1.0, nil]),
    "station_throughput_factor" => pick.([0.3, 1.0, nil]),
    "contact_result" => pick.(["failed", "ok", nil]),
    "observation_result" => pick.(["failed", "ok", nil]),
    "actual_throughput_mb" => pick.([1.0, nil]),
    "estimated_throughput_mb" => pick.([4.0, nil]),
    "required_operator_action" => pick.(["review", nil]),
    "feedback_weight" => pick.([0.5, nil]),
    "image_quality_score" => pick.([0.5, nil]),
    "cloud_cover_fraction" => pick.([0.5, nil]),
    "blur_score" => pick.([0.1, nil]),
    "scheduler_handoff_status" => pick.(["x", nil]),
    "maneuver_id" => pick.(["m1", nil]),
    "execution_uncertainty_status" => pick.(["missing", nil]),
    "timing_3sigma_s" => pick.([3.0, nil]),
    "trust_boundary" => pick.(["tb", nil]),
    "_source_report_trust_boundary" => pick.(["stb", nil]),
    "realized_status" => pick.(["failed", "completed", nil]),
    "contact_success" => pick.([false, true, nil]),
    "observation_success" => pick.([false, true, nil]),
    "feedback_status" => pick.(["matched", nil]),
    "missing_dependency_activity_ids" => pick.([["x"], nil]),
    "diff_status" => pick.(["changed", "removed", "changed"]),
    "source_activity_id" => pick.(["sa1", nil]),
    "replacement_activity_id" => pick.(["ra1", nil]),
    "source_activity_type" => pick.(["command", "observe", "downlink", "planned_contact", "contact", "tracking"]),
    "replacement_activity_type" => pick.(["command", "observe", "downlink", "planned_contact", "contact", "tracking"]),
    "source_direction" => pick.(["uplink", "downlink", "tracking", nil]),
    "replacement_direction" => pick.(["uplink", "downlink", "tracking", nil]),
    "changed_fields" => pick.([["ground_station_id"], ["command_id"], ["target_id"], ["resource_id"], ["latency_s"], ["link_margin_db"], ["status"], ["power_margin"], ["spacecraft_id"], ["product_id"]]),
    "ground_station_id_changed" => pick.([true, nil]),
    "source_ground_station_id" => pick.(["s1", nil]),
    "replacement_ground_station_id" => pick.(["s9", nil]),
    "source_target_id" => pick.(["t1", nil]),
    "replacement_target_id" => pick.(["t9", nil]),
    "source_command_id" => pick.(["c1", nil]),
    "replacement_command_id" => pick.(["c9", nil]),
    "planned_latency_s" => pick.([10.0, nil]),
    "source_latency_s" => pick.([10.0, nil]),
    "replacement_latency_s" => pick.([99.0, nil]),
    "replacement_link_margin_db" => pick.([-1.0, 3.0, nil]),
    "replacement_power_margin" => pick.([0.01, nil]),
    "start_s" => pick.([1.0, nil]),
    "end_s" => pick.([5.0, nil])
  }

  base |> Enum.reject(fn {_, v} -> is_nil(v) and :rand.uniform() < 0.7 end) |> Map.new()
end

Code.compiler_options(ignore_module_conflict: true)

for base <- System.argv() do
  path = "lib/orbital/replanning_evidence/#{base}.ex"
  {old_src, 0} = System.cmd("git", ["show", "#{ref}:packages/orbital_replanning_evidence/#{path}"])
  [_, name] = Regex.run(~r/defmodule ([\w.]+) do/, old_src)
  old_src = String.replace(old_src, "alias __MODULE__.", "alias #{name}.")
  [{old, _}] = Code.compile_string(String.replace(old_src, "defmodule #{name} do", "defmodule Old.#{name} do"))
  new = Module.concat([name])
  mod_keys = Regex.scan(~r/"([a-z_0-9]{3,60})"/, old_src) |> Enum.map(&Enum.at(&1, 1)) |> Enum.uniq() |> Enum.sort()
  vals = ["x", "id_1", 0, 1, 2.5, true, false, ["a"], %{"k" => "v"}, "stale", "failed", "review"]

  safe = fn m, f, a ->
    try do
      apply(m, f, a)
    rescue
      e -> {:raised, e.__struct__}
    end
  end

  fns = for {f, a} <- new.__info__(:functions), function_exported?(old, f, a), a in 1..3, do: {f, a}

  {mism, ne} =
    for i <- 1..8_000, {f, a} <- fns, reduce: {0, 0} do
      {m, n} ->
        r = row.(i)
        r = for k <- mod_keys, :rand.uniform() < 0.3, into: r, do: {k, Enum.random(vals)}
        args = Enum.take([r, "src", i], a)
        args = if a == 3 and f != :pressure_branch, do: [r, "src", %{"resource_margin_threshold" => 0.5}], else: args
        args = if f == :review_row, do: [r, r], else: args
        o = safe.(old, f, args)
        w = safe.(new, f, args)
        {m + if(o == w, do: 0, else: 1), n + if(o in [nil, [], %{}, false, true] or match?({:raised, _}, o), do: 0, else: 1)}
    end

  IO.puts("#{base}: functions #{inspect(fns)} mismatches #{mism}; non-empty #{ne}")
end
