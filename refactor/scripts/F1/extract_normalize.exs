# F1 step 3: move the normalize_activity(ies) call closure out of Timeline into Activity.Normalize.
# Usage (from repo root): elixir refactor/scripts/F1/extract_normalize.exs
root = File.cwd!()
tl_path = Path.join(root, "packages/orbital_planning/lib/orbital_dynamics/timeline.ex")
out_path = Path.join(root, "packages/orbital_planning/lib/orbital_dynamics/activity/normalize.ex")
src = File.read!(tl_path)
lines = String.split(src, "\n")
{:ok, ast} = Code.string_to_quoted(src, columns: true, token_metadata: true)
{:defmodule, _, [_, [do: {:__block__, _, forms}]]} = ast

end_line = fn meta ->
  cond do
    e = meta[:end_of_expression] -> e[:line]
    e = meta[:end] -> e[:line]
    e = meta[:closing] -> e[:line]
    true -> meta[:line]
  end
end

head_of = fn
  {:when, _, [h | _]} -> h
  h -> h
end

# Group forms: [{start_line, end_line, kind, key | attr}]
entries =
  forms
  |> Enum.with_index()
  |> Enum.map(fn {form, idx} ->
    case form do
      {k, meta, [head | _]} when k in [:def, :defp] ->
        {name, _, a} = head_of.(head)
        {:fun, k, {name, if(is_list(a), do: length(a), else: 0)}, meta[:line], end_line.(meta), idx, form}
      {:@, meta, [{attr, _, _}]} -> {:attr, attr, nil, meta[:line], end_line.(meta), idx, form}
      {_, meta, _} -> {:other, nil, nil, meta[:line], end_line.(meta), idx, form}
    end
  end)

# attach preceding @doc/@spec/@impl/@dialyzer to a following def (consecutive)
attached_start = fn entries ->
  entries
  |> Enum.with_index()
  |> Enum.map(fn {{type, _, _, s, _, _, _} = e, i} ->
    if type == :fun do
      back =
        Enum.take(entries, i) |> Enum.reverse()
        |> Enum.take_while(fn {t, attr, _, _, _, _, _} -> t == :attr and attr in [:doc, :spec, :impl, :dialyzer, :typedoc] end)
      case List.last(back) do
        nil -> {e, s}
        {_, _, _, s0, _, _, _} -> {e, s0}
      end
    else
      {e, s}
    end
  end)
end

with_start = attached_start.(entries)

defs =
  for {{:fun, _k, key, _s, _e, _i, form}, _} <- with_start, reduce: %{} do
    acc -> Map.update(acc, key, [form], &(&1 ++ [form]))
  end

byname = Enum.group_by(Map.keys(defs), &elem(&1, 0), &elem(&1, 1))
resolve = fn {n, a} ->
  case Map.get(byname, n) do
    nil -> []
    arities ->
      if a in arities, do: [{n, a}], else: arities |> Enum.filter(&(&1 > a)) |> Enum.map(&{n, &1})
  end
end

# local calls in an AST (pipe-aware, capture-aware); returns list of {name, arity, line, col, kind}
call_sites = fn ast ->
  {_, acc} =
    Macro.prewalk(ast, [], fn
      {:|>, _, [_l, {name, meta, args}]} = n, acc when is_atom(name) and is_list(args) ->
        {n, [{name, length(args) + 1, meta[:line], meta[:column], :pipe} | acc]}
      {:&, _, [{:/, _, [{name, meta, ctx}, arity]}]} = n, acc when is_atom(name) and is_atom(ctx) and is_integer(arity) ->
        {n, [{name, arity, meta[:line], meta[:column], :capture} | acc]}
      {name, meta, args} = n, acc when is_atom(name) and is_list(args) and name not in [:., :__block__, :|>, :&, :@, :{}, :%{}, :%, :<<>>, :=, :when, :->, :fn, :__aliases__, :def, :defp] ->
        {n, [{name, length(args), meta[:line], meta[:column], :call} | acc]}
      n, acc -> {n, acc}
    end)
  acc |> Enum.sort_by(fn {_, _, l, c, kind} -> {l, c, if(kind == :pipe, do: 0, else: 1)} end) |> Enum.uniq_by(fn {_, _, l, c, _} -> {l, c} end)
end

calls = fn forms_list ->
  forms_list |> Enum.flat_map(call_sites) |> Enum.flat_map(fn {n, a, _, _, _} -> resolve.({n, a}) end) |> MapSet.new()
end

walk = fn _w, [], seen -> seen
  walk, [h | t], seen ->
    if h in seen do walk.(walk, t, seen)
    else walk.(walk, MapSet.to_list(calls.(defs[h] || [])) ++ t, MapSet.put(seen, h)) end
end
moved = walk.(walk, [{:normalize_activity, 2}, {:normalize_activities, 2}], MapSet.new())

moved_entries = for {{:fun, k, key, _, e, _, _}, s} <- with_start, key in moved, do: {s, e, k, key}
remaining_forms = for {{:fun, _k, key, _s, _e, _i, form}, _} <- with_start, key not in moved, do: form
other_forms = for {{t, _, _, _, _, _, form}, _} <- with_start, t != :fun, do: form
remaining_ast = remaining_forms ++ other_forms

# which moved fns are called from remaining Timeline code (need to be public, and callers rewritten)
remaining_sites =
  remaining_ast |> Enum.flat_map(call_sites)
  |> Enum.flat_map(fn {n, a, l, c, kind} -> for r <- resolve.({n, a}), r in moved, do: {r, l, c, kind, n} end)
used_from_remaining = remaining_sites |> Enum.map(&elem(&1, 0)) |> MapSet.new()

# attributes
attr_defs =
  for {{:attr, attr, _, s, e, _, _form}, _} <- with_start, attr not in [:doc, :spec, :impl, :moduledoc, :dialyzer], into: %{} do
    {attr, {s, e}}
  end

attr_refs = fn forms_list ->
  forms_list
  |> Enum.flat_map(fn f ->
    {_, acc} = Macro.prewalk(f, [], fn
      {:@, _, [{a, _, ctx}]} = n, acc when is_atom(a) and is_atom(ctx) -> {n, [a | acc]}
      n, acc -> {n, acc} end)
    acc
  end)
  |> MapSet.new()
end

moved_forms = for {{:fun, _, key, _, _, _, form}, _} <- with_start, key in moved, do: form
moved_attrs = attr_refs.(moved_forms) |> Enum.filter(&Map.has_key?(attr_defs, &1)) |> MapSet.new()
# attrs may reference other attrs; closure
moved_attrs =
  Stream.iterate(moved_attrs, fn set ->
    extra = for a <- set, {s, e} = attr_defs[a], reduce: set do
      acc -> text = Enum.slice(lines, (s - 1)..(e - 1)) |> Enum.join("\n")
             Enum.reduce(attr_defs |> Map.keys(), acc, fn b, acc2 -> if String.contains?(text, "@#{b}") and b != a, do: MapSet.put(acc2, b), else: acc2 end)
    end
    extra
  end) |> Enum.take(5) |> List.last()

remaining_attr_refs = attr_refs.(remaining_ast)
shared_attrs = MapSet.intersection(moved_attrs, remaining_attr_refs)
IO.puts("moved fns: #{MapSet.size(moved)}; used from remaining: #{MapSet.size(used_from_remaining)}")
IO.puts("moved attrs: #{inspect(Enum.sort(moved_attrs))}\nshared attrs: #{inspect(Enum.sort(shared_attrs))}")

# --- build new module text
slice = fn s, e -> Enum.slice(lines, (s - 1)..(e - 1)) end
public_keys = for {_s, _e, k, key} <- moved_entries, k == :def, into: MapSet.new(), do: key
need_public = MapSet.union(used_from_remaining, public_keys)

body =
  moved_entries
  |> Enum.sort()
  |> Enum.map(fn {s, e, _k, key} ->
    text = slice.(s, e)
    text =
      if key in need_public do
        Enum.map(text, &String.replace(&1, ~r/^  defp /, "  def "))
      else
        text
      end
    prefix = if key in need_public and key not in public_keys and not Enum.any?(text, &String.starts_with?(&1, "  @doc")), do: ["  @doc false"], else: []
    Enum.join(prefix ++ text, "\n")
  end)
  |> Enum.join("\n\n")

attr_text =
  moved_attrs |> Enum.sort_by(fn a -> elem(attr_defs[a], 0) end)
  |> Enum.map(fn a -> {s, e} = attr_defs[a]; slice.(s, e) |> Enum.join("\n") end)
  |> Enum.join("\n")

header_alias = lines |> Enum.take(20) |> Enum.filter(&String.match?(&1, ~r/^  (alias|require|import) /))
File.write!(out_path, """
defmodule OrbitalDynamics.Activity.Normalize do
  @moduledoc \"\"\"
  Normalizes planned activities into operational timeline activity rows.

  Accepts `OrbitalDynamics.Activity` structs and string- or atom-keyed maps
  (including provider and cadence-import shapes), validates the lifecycle and
  identity fields, and builds the typed activity payload used by repair,
  approval, review and import code. The facet contexts live in
  `OrbitalDynamics.Activity.Normalize.*` and `OrbitalDynamics.Activity.Facet.*`.
  \"\"\"

#{Enum.join(header_alias, "\n")}

#{attr_text}

#{body}
end
""")

# --- rewrite timeline.ex: drop moved ranges (and moved-only attrs), prefix calls
drop = MapSet.new()
drop = Enum.reduce(moved_entries, drop, fn {s, e, _, _}, d -> Enum.reduce(s..e, d, &MapSet.put(&2, &1)) end)
only_moved_attrs = MapSet.difference(moved_attrs, shared_attrs)
drop = Enum.reduce(only_moved_attrs, drop, fn a, d -> {s, e} = attr_defs[a]; Enum.reduce(s..e, d, &MapSet.put(&2, &1)) end)

edits = Enum.group_by(remaining_sites, fn {_, l, _, _, _} -> l end)
new_lines =
  lines |> Enum.with_index(1)
  |> Enum.reject(fn {_, i} -> i in drop end)
  |> Enum.map(fn {text, i} ->
    case edits[i] do
      nil -> text
      es ->
        es |> Enum.sort_by(fn {_, _, c, _, _} -> -c end)
        |> Enum.reduce(text, fn {_key, _l, c, _kind, _n}, acc ->
          {pre, post} = String.split_at(acc, c - 1)
          pre <> "OrbitalDynamics.Activity.Normalize." <> post
        end)
    end
  end)

File.write!(tl_path, Enum.join(new_lines, "\n"))
IO.puts("public moved: #{inspect(Enum.sort(public_keys))}")
