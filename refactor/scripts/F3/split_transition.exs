# F3 step 1: split timeline.ex into cohesive modules plus a delegating facade.
# Usage (repo root): elixir refactor/scripts/F3/split_timeline.exs
# Calls between the new modules are module-qualified; cross-module helpers become public (@doc false).
root = File.cwd!()
base = "packages/orbital_planning/lib/orbital_dynamics"
tl_path = Path.join(root, "#{base}/timeline/transition.ex")
src = File.read!(tl_path)
lines = String.split(src, "\n")
{:ok, ast} = Code.string_to_quoted(src, columns: true, token_metadata: true)
{:defmodule, _, [_, [do: {:__block__, _, forms}]]} = ast


mod = fn n -> "OrbitalDynamics.Timeline.#{n}" end
entries_spec = [
  {"TransitionApplication", [{:transition_application, 3}, {:transition_application_report, 3}, {:transition_application_report, 1}, {:replay_transition_application_report, 4}, {:transition_application_summary, 3}, {:transition_application_summary, 1}, {:transition_selected_activities, 3}, {:transition_selected_activities, 1}, {:annotate_transition_selected_activities, 2}]},
  {"Transition", [{:activity_transition, 2}, {:status_transition, 2}, {:approval_transition, 2}, {:transition_activity_status, 3}, {:transition_activity_status!, 3}, {:transition_activity_approval_status, 3}, {:transition_activity_approval_status!, 3}, {:apply_lifecycle_event, 3}, {:apply_lifecycle_event!, 3}, {:transition_decision, 3}]}
]
order = ["Transition", "TransitionApplication"]
rows_override = []
model_fns = []
cr_mod = "x"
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
        reaching == [] -> "TransitionApplication"
        length(reaching) == 1 -> hd(reaching)
        true -> "Transition"
      end
    {key, o}
  end
# Model-owned functions are reached via Model by everyone; fix Rows override for entries reached via declared owners
IO.puts("owners: " <> inspect(owner |> Map.values() |> Enum.frequencies()))

# attributes
attr_defs = for {{:attr, attr, _, s, e, _form}, _} <- with_start, attr not in [:doc, :spec, :impl, :moduledoc, :dialyzer], into: %{}, do: {attr, {s, e}}
slice = fn s, e -> Enum.slice(lines, (s - 1)..(e - 1)) end

# ---- emission -------------------------------------------------------------------------------
edit_text = fn entry, host ->
  sites = for {n, a, l, c, _k} <- call_sites.(entry.form), r <- resolve.({n, a}), owner[r] != host, do: {l, c, owner[r]}
  text = slice.(entry.s, entry.e) |> Enum.with_index(entry.s)
  by_line = Enum.group_by(sites, &elem(&1, 0))
  Enum.map(text, fn {t, i} ->
    case by_line[i] do
      nil -> t
      es -> es |> Enum.sort_by(fn {_, c, _} -> -c end) |> Enum.reduce(t, fn {_, c, o}, acc ->
        {pre, post} = String.split_at(acc, c - 1)
        pre <> mod.(o) <> "." <> post end)
    end
  end)
end
called_cross = for {k, o} <- owner, e <- defs[k], {n, a, _, _, _} <- call_sites.(e.form), r <- resolve.({n, a}), owner[r] != o, into: MapSet.new(), do: r
public_keys = for {k, es} <- defs, Enum.any?(es, &(&1.kind == :def)), into: MapSet.new(), do: k
docs = %{"Transition" => "Computes lifecycle transitions and applies transition decisions to single activities.", "TransitionApplication" => "Builds transition application reports and summaries over source and replacement timelines."}
for m <- ["Transition", "TransitionApplication"] do
  ents = for {k, o} <- owner, o == m, e <- defs[k], do: {e, k}
  ents = Enum.sort_by(ents, fn {e, _} -> e.s end)
  body = ents |> Enum.map(fn {e, k} ->
    text = edit_text.(e, m)
    pub? = k in called_cross or k in public_keys
    text = if pub?, do: Enum.map(text, &String.replace(&1, ~r/^  defp /, "  def ")), else: text
    prefix = if pub? and not Enum.any?(text, &String.starts_with?(&1, "  @doc")), do: ["  @doc false"], else: []
    Enum.join(prefix ++ text, "\n")
  end) |> Enum.join("\n\n")
  attrs = for {a, {s, e}} <- Enum.sort_by(attr_defs, fn {_, {s, _}} -> s end), String.contains?(body, "@#{a}"), do: slice.(s, e) |> Enum.join("\n")
  aliases = for {al, pat} <- [{"alias Orbital.Artifact.Encoding", "Encoding."}, {"alias OrbitalDynamics.Timeline.RevisionReplay", "RevisionReplay."}], String.contains?(body, pat), do: "  " <> al
  content = "defmodule #{mod.(m)} do\n  @moduledoc \"\"\"\n  #{docs[m]}\n  \"\"\"\n\n#{Enum.join(aliases, "\n")}\n\n#{Enum.join(attrs, "\n")}\n\n#{body}\nend\n" |> String.replace(~r/\n{3,}/, "\n\n")
  File.write!(Path.join(root, "#{base}/timeline/#{Macro.underscore(m)}.ex"), content)
end
moved = for {k, "TransitionApplication"} <- owner, k in public_keys, do: elem(k, 0)
File.write!(Path.join(root, "refactor/scripts/F3/.moved_transition.txt"), Enum.join(Enum.uniq(moved), "\n"))
IO.puts("moved publics: #{inspect(Enum.uniq(moved))}")
