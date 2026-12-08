# P5k: fuzz-snapshot the feedback event builders (realized feedback, operational timeline, timeline
# diff, *_feedback_events). usage (from packages/orbital_replanning_evidence):
#   P5K_SNAP=path P5K_MODE=snap|check mix run ../../refactor/scripts/P5k/snapshot_tail.exs
# "snap" generates seeded args per {module, function}, stores args and results; "check" replays the
# stored args against the current code and prints the modules whose results differ.
ns = "Orbital.ReplanningEvidence."
:rand.seed(:exsss, {7, 8, 9})

harvest_files =
  (Path.wildcard("lib/orbital/replanning_evidence/**/*.ex") ++
     Path.wildcard("../orbital_campaign_evidence/lib/**/*.ex"))
  |> Enum.filter(
    &(&1 =~
        ~r/feedback|maneuver_review|success_values|timeline_diff|execution_uncertainty|activity_timing|operator_review|realized|contact_throughput|command_window|pressure_support/)
  )

all_src = Enum.map_join(harvest_files, "\n", &File.read!/1)
keys = Regex.scan(~r/"([a-z_0-9]{3,60})"/, all_src) |> Enum.map(&Enum.at(&1, 1)) |> Enum.uniq() |> Enum.sort()

cmp =
  (Regex.scan(~r/\["([a-z_0-9]+)"\]\s*(?:==|!=)\s*"([^"]+)"/, all_src) ++
     Regex.scan(~r/\["([a-z_0-9]+)"\] (?:not )?in \[([^\]]*)\]/, all_src) ++
     Regex.scan(~r/"([a-z_0-9]+)" => "([^"]+)"/, all_src))
  |> Enum.flat_map(fn [_, k, v] ->
    for [_, lit] <- Regex.scan(~r/"([^"]+)"/, if(v =~ ~s("), do: v, else: ~s("#{v}"))), do: {k, lit}
  end)
  |> Enum.sort()
  |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

lits =
  (Regex.scan(~r/"([A-Za-z_0-9 \-]{1,40})"/, all_src) |> Enum.map(&Enum.at(&1, 1)) |> Enum.uniq() |> Enum.sort()) ++
    ["id_1", "id_2", "act_1", "st_1", "tgt_1"]

nums = [0, 1, 2, 0.0, 0.2, 0.5, 0.8, 1.0, -1, 1.5, 3, 10.0]
rv = fn -> Enum.random(nums) end
rl = fn -> Enum.random(lits) end

pool = fn ->
  case :rand.uniform(30) do
    1 -> nil
    2 -> ""
    3 -> true
    4 -> false
    5 -> []
    6 -> for(k <- Enum.take_random(keys, 3), into: %{}, do: {k, Enum.random(lits ++ nums)})
    7 -> Enum.take_random(lits, 2)
    n when n in 8..13 -> rv.()
    _ -> rl.()
  end
end

row = fn ->
  density = Enum.random([0.01, 0.03, 0.06])
  base = for k <- keys, :rand.uniform() < density, into: %{}, do: {k, pool.()}

  base =
    Enum.reduce(cmp, base, fn {k, vs}, acc ->
      cond do
        :rand.uniform() < 0.25 -> Map.put(acc, k, Enum.random(vs))
        true -> acc
      end
    end)

  tmpl = [
    {"activity_id", fn -> Enum.random(["a1", "a2", nil]) end},
    {"ground_station_id", fn -> Enum.random(["s1", "s2", nil]) end},
    {"station_id", fn -> Enum.random(["s1", nil]) end},
    {"target_id", fn -> Enum.random(["t1", nil]) end},
    {"timeline_id", fn -> Enum.random(["tl1", nil]) end},
    {"scenario_id", fn -> Enum.random(["sc1", nil]) end},
    {"contact_success_factor", fn -> Enum.random([0.2, 0.9, 1.0, 1.4, "x", nil]) end},
    {"observation_success_factor", fn -> Enum.random([0.2, 0.9, 1.0, nil]) end},
    {"command_success_factor", fn -> Enum.random([0.2, 0.9, 1.0, nil]) end},
    {"maneuver_success_factor", fn -> Enum.random([0.2, 0.9, 1.0, nil]) end},
    {"replacement_command_success_factor", fn -> Enum.random([0.2, 1.0, nil]) end},
    {"station_throughput_factor", fn -> Enum.random([0.2, 1.0, nil]) end},
    {"feedback_weight", fn -> Enum.random([0.5, nil]) end},
    {"image_quality_score", fn -> Enum.random([0.5, nil]) end},
    {"trust_boundary", fn -> Enum.random(["tb", nil]) end},
    {"_source_report_trust_boundary", fn -> Enum.random(["stb", nil]) end},
    {"diff_status", fn -> Enum.random(["changed", "removed", "added", nil]) end},
    {"source_status", fn -> Enum.random(["planned", "completed", nil]) end},
    {"source_activity_id", fn -> Enum.random(["sa1", nil]) end},
    {"replacement_activity_id", fn -> Enum.random(["ra1", nil]) end},
    {"replacement_activity_type", fn -> Enum.random(["command", "maneuver", "observe", "downlink", "tracking", nil]) end},
    {"source_activity_type", fn -> Enum.random(["command", "maneuver", "observe", "downlink", "tracking", "planned_contact", nil]) end},
    {"source_direction", fn -> Enum.random(["downlink", "tracking", "uplink", nil]) end},
    {"required_downlink_mb", fn -> Enum.random([10.0, 5, nil]) end},
    {"planned_downlink_mb", fn -> Enum.random([2.0, 0, nil]) end},
    {"realized_status", fn -> Enum.random(["failed", "completed", "executed", nil]) end},
    {"feedback_status", fn -> Enum.random(["matched", "planned_only", nil]) end},
    {"source_timeline_application", fn -> Enum.random([%{"a" => 1}, nil]) end},
    {"application_status", fn -> Enum.random(["operator_review_required", "ok", nil]) end},
    {"missing_dependency_activity_ids", fn -> Enum.random([["x"], nil]) end}
  ]

  Enum.reduce(tmpl, base, fn {k, f}, acc ->
    if :rand.uniform() < 0.5, do: Map.put(acc, k, f.()), else: acc
  end)
end

tb = fn -> Enum.random([nil, "tb", "", %{"field_keys" => %{"station_throughput_factor" => %{"s1" => "fk"}}, "default" => "dflt"}]) end
factors = fn ->
  for k <- Enum.take_random(["default", "s1", "s2", "t1", "a1", "k1", "x"], :rand.uniform(4)), into: %{}, do: {k, Enum.random([0.1, 0.5, 0.95, 1.0, 1.7, -0.3, nil, "x", 20.0, 3.0])}
end
ids = fn -> Enum.take_random(["s1", "s2", "t1", "a1"], :rand.uniform(4)) end
thr = fn -> Enum.random([0.9, 0.6, nil, 1, 2.0, 5.0, 0.0]) end
hz = fn -> Enum.random([100.0, 0.0, nil, 3600]) end
acts = fn ->
  for _ <- 1..:rand.uniform(3) do
    Enum.random([
      %{"id" => "a1", "scenario_id" => "sc"},
      %{"activity_id" => "a2", "target_id" => "t1", "ground_station_id" => "s1"},
      %{"id" => "a3", "command_id" => "k1", "maneuver_id" => "k1", "activity_type" => "command", "operational_kind" => "maneuver"},
      %{"id" => "a4", "satellite_id" => "k1", "command_type" => "k1"},
      %{}
    ])
  end
end
policy = fn -> Enum.random([%{}, for(k <- Enum.take_random(keys, 25), into: %{}, do: {k, Enum.random(nums)}), %{"maneuver_execution_timing_3sigma_threshold_s" => 1.0, "maneuver_execution_delta_v_3sigma_threshold_km_s" => 0.1, "fuel_margin_threshold" => 0.5, "power_margin_threshold" => 0.3, "thermal_margin_c_threshold" => 5.0, "storage_margin_threshold" => 0.2, "downlink_margin_threshold" => 0.1}]) end
unc = fn -> Enum.random([%{"execution_uncertainty_status" => "missing"}, %{"timing_3sigma_s" => 5.0, "delta_v_3sigma_magnitude_km_s" => 0.5, "execution_uncertainty_source" => "m"}, %{}, nil]) end
sc = fn ->
  for k <- Enum.take_random(["sc1", "sc2", "default", "s1"], :rand.uniform(3)), into: %{} do
    {k, Enum.random([
       %{"fuel_margin" => 0.1, "power_margin" => 0.2, "thermal_margin_c" => 1.0, "storage_margin" => 0.05, "downlink_margin" => 0.01},
       %{"degraded" => true, "mode" => "safe"}, %{"payload_available" => false, "antenna_available" => false},
       %{"spacecraft_available" => false}, %{"mode" => "degraded", "incompatible_activity_types" => ["observe"]},
       %{"payload_available" => false, "degraded" => "yes"}, %{}])}
  end
end
tgs = fn -> for t <- Enum.take_random(["t1", "t2", "default", "x"], :rand.uniform(3)), into: %{}, do: {t, Enum.random([1, 5, 10, 0, nil])} end
dsrc = fn -> Enum.random([%{}, %{"default" => ["a", "b", nil], "s1" => "z"}, nil, %{"s2" => [1]}]) end
anymap = fn -> for(t <- Enum.take_random(["default", "t1", "t2"], :rand.uniform(3)), into: %{}, do: {t, Enum.random([0.3, "poor", "failed", 0.9, nil, "src"])}) end
nstat = fn -> Enum.random([anymap.(), nil]) end

specs = [
  {"RealizedFeedbackPressureEvents", [source: [:row], review_row: [:row, :row], review_row?: [:row], pressure_branch: [:row, :path, :idx], pressure_events: [:row, :path], station_throughput_feedback_event: [:row, :path]]},
  {"OperationalTimelinePressureEvents", [review_row?: [:row], pressure_branch: [:row, :path, :idx], pressure_events: [:row, :path], activity_integrity_context: [:row], integrity_issue_context: [:row]]},
  {"TimelineDiffPressureEvents", [pressure_branch: [:row, :path, :idx], pressure_branch: [:row, :path, :idx, :policy], pressure_events: [:row, :path, :policy]]},
  {"TimelineDiffCommandFeedbackEvents", [pressure_row?: [:row], event: [:row, :path]]},
  {"TimelineDiffDownlinkFeedbackEvents", [pressure_row?: [:row], event: [:row, :path]]},
  {"TimelineDiffManeuverFeedbackEvents", [pressure_row?: [:row], events: [:row, :path], event: [:row, :path], uncertainty_event: [:row, :path]]},
  {"TimelineDiffRemovedFeedbackEvents", [pressure_row?: [:row], events: [:row, :path]]},
  {"TimelineDiffResourceEvents",
   [timeline_diff_changed_resource_margin_pressure_row?: [:row, :policy], timeline_diff_changed_resource_margin_events: [:row, :path, :policy],
    timeline_diff_changed_resource_availability_pressure_row?: [:row], timeline_diff_changed_resource_availability_events: [:row, :path],
    timeline_diff_changed_resource_identity_pressure_row?: [:row], timeline_diff_changed_resource_identity_events: [:row, :path],
    timeline_diff_changed_station_throughput_pressure_row?: [:row, :policy], timeline_diff_changed_station_throughput_events: [:row, :path, :policy]]},
  {"TimelineDiffContactCommandIdentity",
   [timeline_diff_changed_contact_identity_pressure_row?: [:row], timeline_diff_changed_contact_identity_events: [:row, :path],
    timeline_diff_changed_command_identity_pressure_row?: [:row], timeline_diff_changed_command_identity_events: [:row, :path]]},
  {"TimelineDiffCollectionLatency", [timeline_diff_changed_collection_latency_pressure_row?: [:row], timeline_diff_changed_collection_latency_events: [:row, :path]]},
  {"TimelineDiffContact.FeedbackEvents", [pressure_row?: [:row], event: [:row, :path]]},
  {"TimelineDiffContact.LinkQuality", [timeline_diff_changed_link_quality_pressure_row?: [:row], timeline_diff_changed_link_quality_events: [:row, :path]]},
  {"TimelineDiffObservation.Events",
   [timeline_diff_changed_observation_lighting_event: [:row, :path], timeline_diff_changed_observation_pointing_event: [:row, :path],
    timeline_diff_changed_observation_target_priority_event: [:row, :path], build: [:row, :path], timeline_diff_changed_observation_event: [:row, :path]]},
  {"TimelineDiffObservation.Identity",
   [timeline_diff_changed_observation_target_identity_event: [:row, :path], timeline_diff_changed_observation_product_identity_event: [:row, :path]]},
  {"ManeuverReviewOperationalFeedback", [pressure_events: [:row, :path], pressure_event: [:row, :path], pressure_branch: [:row, :path, :idx]]},
  {"CommandWindowOperationalFeedback", [pressure_event: [:row, :path], pressure_branch: [:row, :path, :idx]]},
  {"StationFeedbackEvents", [station_throughput: [:factors, :ids, :thr, :hz, :tb], contact_success: [:factors, :ids, :thr, :hz, :tb]]},
  {"ActivitySuccessFeedbackEvents", [maneuver: [:factors, :acts, :thr, :hz, :tb], command: [:factors, :acts, :thr, :hz, :tb]]},
  {"DownlinkDemandFeedbackEvents", [events: [:tgs, :dsrc, :ids, :thr5, :hz, :tb]]},
  {"ManeuverExecutionUncertaintyFeedbackEvents", [events: [:uncmap, :acts, :policy, :hz, :tb]]},
  {"ObservationFeedbackEvents", [success: [:factors, :ids, :tgs, :thr, :hz, :tb], quality: [:anymap, :nstat, :nstat, :anymap, :anymap, :ids, :tgs, :thr, :hz, :tb]]},
  {"SpacecraftResourceFeedbackEvents", [margin: [:sc, :policy, :hz, :tb], availability: [:sc, :hz, :tb]]},
  {"TargetPriorityFeedbackEvents", [events: [:tgs, :ids, :thr5, :hz, :tb]]}
]

gen = fn
  :row -> row.()
  :path -> Enum.random(["src_path", "source_feedback", nil])
  :idx -> :rand.uniform(5)
  :policy -> policy.()
  :factors -> factors.()
  :ids -> ids.()
  :thr -> thr.()
  :thr5 -> Enum.random([0, 5, nil, 1.0])
  :hz -> hz.()
  :tb -> tb.()
  :acts -> acts.()
  :tgs -> tgs.()
  :dsrc -> dsrc.()
  :uncmap -> for(k <- Enum.take_random(["default", "k1", "a1"], :rand.uniform(3)), into: %{}, do: {k, unc.()})
  :sc -> sc.()
  :anymap -> anymap.()
  :nstat -> nstat.()
end

mode = System.fetch_env!("P5K_MODE")
path = System.fetch_env!("P5K_SNAP")
n = String.to_integer(System.get_env("P5K_N", "1500"))

calls =
  if mode == "check" do
    :erlang.binary_to_term(File.read!(path <> ".args"))
  else
    for {m, funs} <- specs, {f, argspec} <- funs, i <- 1..n do
      {m, f, i, Enum.map(argspec, gen)}
    end
  end

results =
  for {m, f, i, args} <- calls do
    mod = Module.concat([ns <> m])
    Code.ensure_loaded!(mod)

    res =
      if function_exported?(mod, f, length(args)) do
        try do
          apply(mod, f, args)
        rescue
          e -> {:raised, e.__struct__}
        end
      else
        :not_exported
      end

    {{m, f, length(args), i}, res}
  end
  |> Map.new()

case mode do
  "snap" ->
    File.write!(path, :erlang.term_to_binary(results))
    File.write!(path <> ".args", :erlang.term_to_binary(calls))

    results
    |> Enum.group_by(fn {{m, f, a, _}, _} -> {m, f, a} end, &elem(&1, 1))
    |> Enum.sort()
    |> Enum.each(fn {k, rs} ->
      ne = Enum.count(rs, &(&1 not in [nil, [], %{}, false, true, :not_exported] and not match?({:raised, _}, &1)))
      raised = Enum.count(rs, &match?({:raised, _}, &1))
      IO.puts("#{inspect(k)}: #{length(rs)} calls, #{ne} non-empty, #{raised} raised")
    end)

  "check" ->
    old = :erlang.binary_to_term(File.read!(path))
    bad = for {k, v} <- results, old[k] != v, do: k
    IO.inspect(length(bad), label: "mismatched calls")
    IO.inspect(bad |> Enum.map(fn {m, f, a, _} -> {m, f, a} end) |> Enum.uniq(), label: "mismatched fns")
end
