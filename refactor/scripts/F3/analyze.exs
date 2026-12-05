# Usage: elixir refactor/scripts/F3/analyze.exs  -- prints per-group closures and shared helpers.
groups = %{
  "Report" => [{:operational_report, 2}, {:model_limits, 0}, {:contact_timeline_row?, 1}, {:command_timeline_row?, 1}, {:normalize_contact_direction, 1}],
  "Integrity" => [{:integrity_report, 2}],
  "CandidateRejection" => [{:candidate_rejection_report, 2}],
  "Diff" => [{:diff_report, 3}, {:diff_report, 1}, {:diff_summary, 3}, {:diff_summary, 1}, {:dependency_impact_summary, 3}, {:timeline_link, 2}],
  "Publication" => [{:publication_summary, 2}],
  "Transition" => [{:activity_transition, 2}, {:status_transition, 2}, {:approval_transition, 2}, {:transition_activity_status, 3}, {:transition_activity_status!, 3}, {:transition_activity_approval_status, 3}, {:transition_activity_approval_status!, 3}, {:apply_lifecycle_event, 3}, {:apply_lifecycle_event!, 3}, {:transition_decision, 3}, {:transition_application, 3}, {:transition_application_report, 3}, {:transition_application_report, 1}, {:replay_transition_application_report, 3}, {:transition_application_summary, 3}, {:transition_application_summary, 1}, {:transition_selected_activities, 3}, {:transition_selected_activities, 1}],
  "ActivityState" => [{:activity_precondition_summary, 1}, {:activity_status_state, 2}, {:activity_approval_state, 2}, {:activity_lifecycle_state, 2}, {:lifecycle_state_summary, 3}],
  "Preservation" => [{:preservation_report, 2}, {:preservation_status, 2}, {:protection_decision, 2}]
}
src = File.read!("packages/orbital_planning/lib/orbital_dynamics/timeline.ex")
{:ok, ast} = Code.string_to_quoted(src, columns: true, token_metadata: true)
{:defmodule, _, [_, [do: {:__block__, _, forms}]]} = ast
defs = for {k, _m, [head | _] = args} <- forms, k in [:def, :defp], reduce: %{} do
  acc ->
    head = case head do {:when, _, [h | _]} -> h; h -> h end
    {name, _, a} = head
    Map.update(acc, {name, if(is_list(a), do: length(a), else: 0)}, [args], &(&1 ++ [args]))
end
byname = Enum.group_by(Map.keys(defs), &elem(&1, 0), &elem(&1, 1))
resolve = fn {n, a} -> case Map.get(byname, n) do nil -> []; ar -> if a in ar, do: [{n, a}], else: ar |> Enum.filter(&(&1 > a)) |> Enum.map(&{n, &1}) end end
calls = fn args ->
  {_, acc} = Macro.prewalk(args, [], fn
    {:&, _, [{:/, _, [{n, _, c}, a]}]} = x, acc when is_atom(n) and is_atom(c) and is_integer(a) -> {x, [{n, a} | acc]}
    {n, _, a} = x, acc when is_atom(n) and is_list(a) -> {x, [{n, length(a)} | acc]}
    x, acc -> {x, acc} end)
  acc |> Enum.flat_map(resolve) |> MapSet.new()
end
closure = fn start ->
  w = fn _w, [], seen -> seen
    w, [h | t], seen -> if h in seen, do: w.(w, t, seen), else: w.(w, MapSet.to_list(Enum.reduce(defs[h] || [], MapSet.new(), &MapSet.union(&2, calls.(&1)))) ++ t, MapSet.put(seen, h)) end
  w.(w, start, MapSet.new())
end
cl = for {g, es} <- groups, into: %{}, do: {g, closure.(es)}
all_pub = groups |> Map.values() |> List.flatten() |> MapSet.new()
IO.puts("defs total #{map_size(defs)}")
for {g, c} <- cl, do: IO.puts("#{g}: #{MapSet.size(c)}")
owners = for k <- Map.keys(defs), into: %{}, do: {k, for({g, c} <- cl, k in c, do: g) |> Enum.sort()}
shared = for {k, o} <- owners, length(o) > 1, do: {k, o}
unowned = for {k, []} <- owners, do: k
IO.puts("shared: #{length(shared)}")
for {k, o} <- Enum.sort(shared), do: IO.puts("  #{inspect(k)} #{inspect(o)}")
IO.puts("unowned: #{inspect(unowned)}")
