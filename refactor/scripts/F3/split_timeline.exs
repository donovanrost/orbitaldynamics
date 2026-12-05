# F3 step 1: split timeline.ex into cohesive modules plus a delegating facade.
# Usage (repo root): elixir refactor/scripts/F3/split_timeline.exs
# Calls between the new modules are module-qualified; cross-module helpers become public (@doc false).
root = File.cwd!()
base = "packages/orbital_planning/lib/orbital_dynamics"
tl_path = Path.join(root, "#{base}/timeline.ex")
src = File.read!(tl_path)
lines = String.split(src, "\n")
{:ok, ast} = Code.string_to_quoted(src, columns: true, token_metadata: true)
{:defmodule, _, [_, [do: {:__block__, _, forms}]]} = ast

mod = fn n -> "OrbitalDynamics.Timeline.#{n}" end
cr_mod = "OrbitalDynamics.CampaignPlanner.CandidateRejection"

entries_spec = [
  {"Model", [{:capabilities, 0}, {:model_limits, 0}]},
  {"Report", [{:operational_report, 2}, {:contact_timeline_row?, 1}, {:command_timeline_row?, 1}, {:normalize_contact_direction, 1}]},
  {"Integrity", [{:integrity_report, 2}]},
  {"CandidateRejection", [{:candidate_rejection_report, 2}]},
  {"Diff", [{:diff_report, 3}, {:diff_report, 1}, {:diff_summary, 3}, {:diff_summary, 1}, {:dependency_impact_summary, 3}, {:timeline_link, 2}]},
  {"Publication", [{:publication_summary, 2}]},
  {"Transition", [{:activity_transition, 2}, {:status_transition, 2}, {:approval_transition, 2}, {:transition_activity_status, 3}, {:transition_activity_status!, 3}, {:transition_activity_approval_status, 3}, {:transition_activity_approval_status!, 3}, {:apply_lifecycle_event, 3}, {:apply_lifecycle_event!, 3}, {:transition_decision, 3}, {:transition_application, 3}, {:transition_application_report, 3}, {:transition_application_report, 1}, {:replay_transition_application_report, 4}, {:transition_application_summary, 3}, {:transition_application_summary, 1}, {:transition_selected_activities, 3}, {:transition_selected_activities, 1}]},
  {"ActivityState", [{:activity_precondition_summary, 1}, {:activity_status_state, 2}, {:activity_approval_state, 2}, {:activity_lifecycle_state, 2}, {:lifecycle_state_summary, 3}]},
  {"Preservation", [{:preservation_report, 2}, {:preservation_status, 2}, {:protection_decision, 2}]}
]
order = ["Preservation", "Integrity", "Diff", "ActivityState", "Transition", "Publication", "Report", "CandidateRejection"]
rows_override = [:status_transition, :approval_transition, :changed_fields, :approval_protected?, :preservation_sensitive_source?, :review_significant_change?, :invalid_activity_state_row?, :optional_activity_to_map, :activity_input_to_timeline_row]
model_fns = [:field_alias_metadata, :field_path_metadata, :capacity_value_path_metadata, :provider_direction_aliases, :activity_status_aliases, :approval_status_aliases]

end_line = fn meta ->
  cond do
    e = meta[:end_of_expression] -> e[:line]
    e = meta[:end] -> e[:line]
    e = meta[:closing] -> e[:line]
    true -> meta[:line]
  end
end
head_of = fn {:when, _, [h | _]} -> h; h -> h end

entries =
  forms |> Enum.map(fn
    {k, meta, [head | _]} = form when k in [:def, :defp] ->
      {name, _, a} = head_of.(head)
      {:fun, k, {name, if(is_list(a), do: length(a), else: 0)}, meta[:line], end_line.(meta), form}
    {:@, meta, [{attr, _, _}]} = form -> {:attr, attr, nil, meta[:line], end_line.(meta), form}
    {_, meta, _} = form -> {:other, nil, nil, meta[:line], end_line.(meta), form}
  end)

with_start =
  entries |> Enum.with_index() |> Enum.map(fn {{type, _, _, s, _, _} = e, i} ->
    if type == :fun do
      back = Enum.take(entries, i) |> Enum.reverse() |> Enum.take_while(fn {t, attr, _, _, _, _} -> t == :attr and attr in [:doc, :spec, :impl, :dialyzer, :typedoc] end)
      case List.last(back) do nil -> {e, s}; {_, _, _, s0, _, _} -> {e, s0} end
    else {e, s} end
  end)

fun_entries = for {{:fun, k, key, _s, e, form}, s} <- with_start, do: %{kind: k, key: key, s: s, e: e, form: form}
defs = Enum.group_by(fun_entries, & &1.key)
byname = Enum.group_by(Map.keys(defs), &elem(&1, 0), &elem(&1, 1))
resolve = fn {n, a} -> case Map.get(byname, n) do nil -> []; ar -> if a in ar, do: [{n, a}], else: ar |> Enum.filter(&(&1 > a)) |> Enum.map(&{n, &1}) end end

call_sites = fn ast ->
  {_, acc} = Macro.prewalk(ast, [], fn
    {:|>, _, [_l, {name, meta, args}]} = n, acc when is_atom(name) and is_list(args) -> {n, [{name, length(args) + 1, meta[:line], meta[:column], :pipe} | acc]}
    {:&, _, [{:/, _, [{name, meta, ctx}, arity]}]} = n, acc when is_atom(name) and is_atom(ctx) and is_integer(arity) -> {n, [{name, arity, meta[:line], meta[:column], :capture} | acc]}
    {name, meta, args} = n, acc when is_atom(name) and is_list(args) and name not in [:., :__block__, :|>, :&, :@, :{}, :%{}, :%, :<<>>, :=, :when, :->, :fn, :__aliases__, :def, :defp] -> {n, [{name, length(args), meta[:line], meta[:column], :call} | acc]}
    n, acc -> {n, acc}
  end)
  acc |> Enum.sort_by(fn {_, _, l, c, kind} -> {l, c, if(kind == :pipe, do: 0, else: 1)} end) |> Enum.uniq_by(fn {_, _, l, c, _} -> {l, c} end)
end

fn_calls = fn key -> for e <- defs[key], {n, a, _, _, _} <- call_sites.(e.form), r <- resolve.({n, a}), uniq: true, do: r end
walk = fn _w, [], seen -> seen
  w, [h | t], seen -> if h in seen, do: w.(w, t, seen), else: w.(w, fn_calls.(h) ++ t, MapSet.put(seen, h)) end
closure = fn start -> walk.(walk, start, MapSet.new()) end

declared = for {g, es} <- entries_spec, e <- es, into: %{}, do: {e, g}
cl = for {g, es} <- entries_spec, into: %{}, do: {g, closure.(es)}
owner =
  for key <- Map.keys(defs), into: %{} do
    {n, _} = key
    reaching = for {g, c} <- cl, key in c, do: g
    o =
      cond do
        Map.has_key?(declared, key) -> declared[key]
        n in model_fns -> "Model"
        n in rows_override -> "Rows"
        reaching == [] -> raise "unowned #{inspect(key)}"
        length(reaching) == 1 -> hd(reaching)
        length(reaching) == 2 -> Enum.min_by(reaching, fn g -> Enum.find_index(order, &(&1 == g)) || 99 end)
        true -> "Rows"
      end
    {key, o}
  end
# Model-owned functions are reached via Model by everyone; fix Rows override for entries reached via declared owners
IO.puts("owners: " <> inspect(owner |> Map.values() |> Enum.frequencies()))

# attributes
attr_defs = for {{:attr, attr, _, s, e, _form}, _} <- with_start, attr not in [:doc, :spec, :impl, :moduledoc, :dialyzer], into: %{}, do: {attr, {s, e}}
slice = fn s, e -> Enum.slice(lines, (s - 1)..(e - 1)) end
attr_text = fn a -> {s, e} = attr_defs[a]; Enum.join(slice.(s, e), "\n") end
attr_refs = fn forms_list ->
  forms_list |> Enum.flat_map(fn f ->
    {_, acc} = Macro.prewalk(f, [], fn {:@, _, [{a, _, ctx}]} = n, acc when is_atom(a) and is_atom(ctx) -> {n, [a | acc]}; n, acc -> {n, acc} end)
    acc end) |> Enum.filter(&Map.has_key?(attr_defs, &1)) |> MapSet.new()
end
attr_deps = fn a ->
  t = attr_text.(a)
  attr_defs |> Map.keys() |> Enum.filter(&(&1 != a and Regex.match?(~r/@#{&1}(?![a-z_0-9?!])/, t))) |> MapSet.new()
end
modules = Enum.map(entries_spec, &elem(&1, 0)) ++ ["Rows"]
modules = Enum.uniq(modules)
needs = for m <- modules, into: %{} do
  fs = for {k, o} <- owner, o == m, e <- defs[k], do: e.form
  direct = attr_refs.(fs)
  full = Stream.iterate(direct, fn set -> Enum.reduce(set, set, &MapSet.union(&2, attr_deps.(&1))) end) |> Enum.take(6) |> List.last()
  {m, full}
end
# attrs needed by several modules live in Model (fixpoint on dependencies)
holders = fn a -> for {m, s} <- needs, a in s, do: m end
shared_attrs = for a <- Map.keys(attr_defs), length(holders.(a)) > 1, into: MapSet.new(), do: a
needs = Map.update!(needs, "Model", fn s -> Enum.reduce(shared_attrs, s, &MapSet.put(&2, &1)) end)
needs = Map.update!(needs, "Model", fn s -> Stream.iterate(s, fn set -> Enum.reduce(set, set, &MapSet.union(&2, attr_deps.(&1))) end) |> Enum.take(6) |> List.last() end)
IO.puts("shared attrs: #{inspect(Enum.sort(MapSet.to_list(shared_attrs)))}")
model_attrs = needs["Model"]

# call-site edits per host module
edit_text = fn entry, host ->
  sites = for {n, a, l, c, _k} <- call_sites.(entry.form), r <- resolve.({n, a}), owner[r] != host, do: {l, c, owner[r]}
  text = slice.(entry.s, entry.e) |> Enum.with_index(entry.s)
  by_line = Enum.group_by(sites, &elem(&1, 0))
  Enum.map(text, fn {t, i} ->
    case by_line[i] do
      nil -> t
      es -> es |> Enum.sort_by(fn {_, c, _} -> -c end) |> Enum.reduce(t, fn {_, c, o}, acc ->
        {pre, post} = String.split_at(acc, c - 1)
        pre <> (if o == "CandidateRejection", do: cr_mod, else: mod.(o)) <> "." <> post end)
    end
  end)
end

called_cross = for {k, o} <- owner, e <- defs[k], {n, a, _, _, _} <- call_sites.(e.form), r <- resolve.({n, a}), owner[r] != o, into: MapSet.new(), do: r
public_keys = for {k, es} <- defs, Enum.any?(es, &(&1.kind == :def)), into: MapSet.new(), do: k

moduledocs = %{
  "Model" => "Declared vocabulary, model limits and capabilities of the timeline reports.",
  "Rows" => "Row-level classification and transition helpers shared by the timeline modules.",
  "Report" => "Builds the `operational_timeline_report.v1` artifact and classifies timeline rows.",
  "Integrity" => "Builds the `timeline_integrity_report.v1` artifact.",
  "CandidateRejection" => "Builds the `candidate_rejection_report.v1` artifact from campaign candidates.",
  "Diff" => "Builds timeline diff reports, summaries and dependency-impact summaries between two timelines.",
  "Publication" => "Builds the `timeline_publication_summary.v1` artifact.",
  "Transition" => "Computes lifecycle transitions and applies transition decisions to activities.",
  "ActivityState" => "Builds per-activity state artifacts (status, approval, lifecycle, preconditions) and the lifecycle state summary.",
  "Preservation" => "Builds preservation reports and protection decisions for timeline activities."
}

out_dir = Path.join(root, "#{base}/timeline")
for m <- modules do
  ents = for {k, o} <- owner, o == m, e <- defs[k], do: {e, k}
  ents = Enum.sort_by(ents, fn {e, _} -> e.s end)
  body =
    ents |> Enum.map(fn {e, k} ->
      text = edit_text.(e, m)
      pub? = k in called_cross or k in public_keys
      text = if pub?, do: Enum.map(text, &String.replace(&1, ~r/^  defp /, "  def ")), else: text
      prefix = if pub? and k not in public_keys or (pub? and not Enum.any?(text, &String.starts_with?(&1, "  @doc"))), do: ["  @doc false"], else: []
      Enum.join(prefix ++ text, "\n")
    end) |> Enum.join("\n\n")
  my_attrs = needs[m] |> MapSet.to_list() |> Enum.sort_by(fn a -> elem(attr_defs[a], 0) end)
  attr_lines =
    my_attrs |> Enum.map(fn a ->
      cond do
        m == "Model" -> attr_text.(a)
        a in model_attrs -> "  @#{a} #{mod.("Model")}.#{a}()"
        true -> attr_text.(a)
      end
    end) |> Enum.join("\n")
  model_defs = if m == "Model", do: for(a <- my_attrs, a in shared_attrs, do: "  @doc false\n  def #{a}, do: @#{a}") |> Enum.join("\n\n"), else: ""
  aliases = for {al, pat} <- [{"alias Orbital.Artifact.Encoding", "Encoding."}, {"alias OrbitalDynamics.Timeline.RevisionReplay", "RevisionReplay."}], String.contains?(body, pat), do: "  " <> al
  name = if m == "CandidateRejection", do: cr_mod, else: mod.(m)
  content = """
  defmodule #{name} do
    @moduledoc \"\"\"
    #{moduledocs[m]}
    \"\"\"

  #{Enum.join(aliases, "\n")}

  #{attr_lines}

  #{body}

  #{model_defs}
  end
  """ |> String.replace(~r/\n{3,}/, "\n\n")
  path =
    if m == "CandidateRejection",
      do: Path.join(root, "packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/candidate_rejection.ex"),
      else: Path.join(out_dir, Macro.underscore(m) <> ".ex")
  File.write!(path, content)
end

# facade
mapped = for g <- Enum.map(entries_spec, &elem(&1, 0)), {k, _} <- Enum.filter(declared, fn {_, gg} -> gg == g end) |> Enum.map(fn {k, g2} -> {k, g2} end), do: {g, k}
delegates =
  for {g, {name, arity}} <- Enum.sort_by(mapped, fn {_g, {n, a}} -> {Atom.to_string(n), a} end), g != "CandidateRejection" do
    clause = defs[{name, arity}] |> Enum.map(& &1.form)
    defaults =
      Enum.find_value(clause, %{}, fn {_k, _, [head | _]} ->
        {_, _, args} = head_of.(head)
        d = for {{:\\, _, [_, dv]}, i} <- Enum.with_index(args || []), into: %{}, do: {i, Macro.to_string(dv)}
        if map_size(d) > 0, do: d
      end)
    args = for i <- 0..(arity - 1)//1, do: if(defaults[i], do: "arg#{i} \\\\ #{defaults[i]}", else: "arg#{i}")
    "  defdelegate #{name}(#{Enum.join(args, ", ")}), to: #{mod.(g)}"
  end
File.write!(tl_path, """
defmodule OrbitalDynamics.Timeline do
  @moduledoc \"\"\"
  Public facade of the operational timeline: reports, diffs, transitions and preservation.

  Every function delegates to the module that implements it
  (`Timeline.Report`, `Integrity`, `Diff`, `Publication`, `Transition`, `ActivityState`,
  `Preservation` and `Model`).
  \"\"\"

#{Enum.join(delegates, "\n")}
end
""")
IO.puts("done")
