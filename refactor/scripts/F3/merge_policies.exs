# F3 step 4: fold small policy modules into the module that owns them.
# Usage (repo root): elixir refactor/scripts/F3/merge_policies.exs <target.ex> <SourceModule> [<SourceModule> ...]
# - Source functions become private unless referenced from outside the target; wrappers in the target
#   that only forward to a source function are dropped and their callers repointed.
# - Source files are deleted; external `Source.f(` references become `Target.f(`.
[target_path | sources] = System.argv()
opts = [literal_encoder: &{:ok, {:__block__, &2, [&1]}}, token_metadata: true, unescape: false, columns: true, emit_warnings: false]
parse = fn path -> Code.string_to_quoted_with_comments!(File.read!(path), opts) end
fmt = fn ast, comments -> (Code.quoted_to_algebra(ast, comments: comments, escape: false) |> Inspect.Algebra.format(98) |> IO.iodata_to_binary()) <> "\n" end
modname = fn {:__aliases__, _, p} -> Enum.join(p, ".") end
all_files = Path.wildcard("packages/*/lib/**/*.ex") ++ Path.wildcard("packages/*/test/**/*.{ex,exs}")
src_files = for s <- sources, into: %{} do
  f = Enum.find(all_files, fn f -> File.read!(f) =~ "defmodule #{s} do" end) || raise "no file for #{s}"
  {s, f}
end
{t_ast, t_comments} = parse.(target_path)
{:defmodule, tdm, [t_name, [{tdok, {:__block__, tbm, t_forms}}]]} = t_ast
t_mod = modname.(t_name)
nometa = fn x -> Macro.prewalk(x, fn {a, _, c} when is_atom(c) -> {a, [], nil}; {a, _, b} -> {a, [], b}; n -> n end) end
head_of = fn {:when, _, [h, _]} -> h; h -> h end
key_of = fn {_, _, [head | _]} -> {n, _, a} = head_of.(head); {n, length(a || [])} end

src_forms =
  for {s, f} <- src_files, reduce: %{} do
    acc ->
      {ast, comments} = parse.(f)
      {:defmodule, _, [_, [{_, body}]]} = ast
      forms = case body do {:__block__, _, fs} -> fs; one -> [one] end
      Map.put(acc, s, {forms, comments})
  end

# external usage of source functions: references anywhere except target and source files
ext_text = for f <- all_files, f != target_path, f not in Map.values(src_files), into: %{}, do: {f, File.read!(f)}
used_ext = fn s, name -> Enum.any?(ext_text, fn {_, t} -> Regex.match?(~r/#{Regex.escape(s)}\.#{Regex.escape(Atom.to_string(name))}(?![A-Za-z0-9_])/, t) end) end

# 1. drop wrappers in target that only forward to a source function
wrapper_target = fn allowed ->
 fn
  {k, _, [head, [{{:__block__, _, [:do]}, body}]]} when k in [:def, :defp] ->
    {w, _, hargs} = head_of.(head)
    hargs = hargs || []
    case body do
      {{:., _, [{:__aliases__, _, p}, f]}, _, cargs} ->
        if Enum.join(p, ".") in allowed and nometa.(hargs) == nometa.(cargs), do: {w, length(hargs), f, k}
      _ -> nil
    end
  _ -> nil
 end
end
wrapper_target_t = wrapper_target.(sources)
wrapper_target_s = wrapper_target.([t_mod | sources])
{wrappers, t_forms} =
  Enum.reduce(t_forms, {%{}, []}, fn form, {ws, keep} ->
    case (case form do {k, _, _} when k in [:def, :defp] -> wrapper_target_t.(form); _ -> nil end) do
      {w, ar, f, kind} -> {Map.put(ws, {w, ar}, {f, kind}), keep}
      nil -> {ws, [form | keep]}
    end
  end)
t_forms = Enum.reverse(t_forms)
# drop dangling @doc/@spec directly preceding removed wrapper: handled by formatter leaving docs; remove @doc attrs followed by non-def
t_forms = t_forms |> Enum.with_index() |> Enum.reject(fn {{:@, _, [{a, _, _}]}, i} when a in [:doc, :spec] ->
    case Enum.at(t_forms, i + 1) do {k, _, _} when k in [:def, :defp] -> false; {:@, _, [{a2, _, _}]} when a2 in [:doc, :spec] -> false; _ -> true end
  _ -> false end) |> Enum.map(&elem(&1, 0))

# 1b. drop forwarding wrappers inside the sources (they forward to another merged module)
{wrappers, src_forms} =
  Enum.reduce(src_forms, {wrappers, %{}}, fn {s, {forms, comments}}, {ws, acc} ->
    {ws, kept} =
      Enum.reduce(forms, {ws, []}, fn form, {ws2, keep} ->
        case (case form do {k, _, _} when k in [:def, :defp] -> wrapper_target_s.(form); _ -> nil end) do
          {w, ar, f, kind} -> {Map.put(ws2, {w, ar}, {f, kind}), keep}
          nil -> {ws2, [form | keep]}
        end
      end)
    kept = Enum.reverse(kept)
    kept = kept |> Enum.with_index() |> Enum.reject(fn {{:@, _, [{a, _, _}]}, i} when a in [:doc, :spec] ->
        case Enum.at(kept, i + 1) do {k, _, _} when k in [:def, :defp] -> false; {:@, _, [{a2, _, _}]} when a2 in [:doc, :spec] -> false; _ -> true end
      _ -> false end) |> Enum.map(&elem(&1, 0))
    {ws, Map.put(acc, s, {kept, comments})}
  end)

# 2. collect source defs and attrs
t_keys = for {k, _, _} = f <- t_forms, k in [:def, :defp], into: MapSet.new(), do: key_of.(f)
t_attrs = for {:@, _, [{a, _, [v]}]} <- t_forms, a not in [:doc, :moduledoc, :spec, :impl, :dialyzer], into: %{}, do: {a, Macro.to_string(v)}
new_forms =
  for {s, {forms, _}} <- src_forms, form <- forms, reduce: [] do
    acc ->
      case form do
        {:@, _, [{a, _, _}]} when a in [:moduledoc] -> acc
        {:@, _, [{a, _, [v]}]} = f when a not in [:doc, :spec, :impl, :dialyzer] ->
          if t_attrs[a] == Macro.to_string(v), do: acc, else: if(Map.has_key?(t_attrs, a), do: raise("attr clash #{a} from #{s}"), else: acc ++ [f])
        {k, m, [head | rest]} when k in [:def, :defp] ->
          key = key_of.({k, m, [head | rest]})
          dup? = key in t_keys and Enum.any?(t_forms, fn f -> match?({kk, _, _} when kk in [:def, :defp], f) and key_of.(f) == key and nometa.(put_elem(f, 0, :def)) == nometa.({:def, m, [head | rest]}) end)
          if key in t_keys and not dup?, do: raise("collision #{inspect(key)} from #{s}")
          {n, _} = key
          if dup?, do: acc, else: (
          vis = if k == :def and used_ext.(s, n), do: :def, else: :defp
          vis = if Enum.any?(wrappers, fn {_, {f, kind}} -> f == n and kind == :def end), do: :def, else: vis
          acc ++ [{vis, m, [head | rest]}])
        {:alias, _, _} = f -> acc ++ [f]
        f -> acc ++ [f]
      end
  end
# drop @doc false directly before :defp conversions is fine; drop duplicate alias lines
new_forms = Enum.uniq_by(new_forms, fn {:alias, _, a} -> {:alias, Macro.to_string(a)}; f -> make_ref() |> then(fn r -> {f, r} end) end)
t_aliases = for {:alias, _, a} <- t_forms, do: Macro.to_string(a)
new_forms = Enum.reject(new_forms, fn {:alias, _, a} -> Macro.to_string(a) in t_aliases; _ -> false end)
all_forms = t_forms ++ new_forms

# 3. rewrite references: Source.f( -> f( (local), wrapper w( -> f(
wrapper_map = for {{w, ar}, {f, _}} <- wrappers, into: %{}, do: {{w, ar}, f}
rewrite = fn forms ->
  Macro.prewalk(forms, fn
    {{:., _, [{:__aliases__, _, p}, f]}, m, args} = n when is_list(args) ->
      if Enum.join(p, ".") in sources or Enum.join(p, ".") == t_mod, do: {f, Keyword.drop(m, [:no_parens]), args}, else: n
    {w, m, args} = n when is_atom(w) and is_list(args) and args != [] ->
      case wrapper_map[{w, length(args)}] do nil -> n; f -> {f, m, args} end
    {:&, am, [{:/, sm, [{w, wm, ctx}, {:__block__, bm, [ar]}]}]} = n when is_atom(w) and is_atom(ctx) ->
      case wrapper_map[{w, ar}] do nil -> n; f -> {:&, am, [{:/, sm, [{f, wm, ctx}, {:__block__, bm, [ar]}]}]} end
    n -> n
  end)
end
# remote capture of source function e.g. &Source.f/1 -> &f/1
rewrite_caps = fn forms ->
  Macro.prewalk(forms, fn
    {:&, am, [{:/, sm, [{{:., _, [{:__aliases__, _, p}, f]}, wm, []}, ar]}]} = n ->
      if Enum.join(p, ".") in sources, do: {:&, am, [{:/, sm, [{f, Keyword.delete(wm, :no_parens), nil}, ar]}]}, else: n
    n -> n
  end)
end
all_forms = all_forms |> rewrite_caps.() |> rewrite.()
all_comments = t_comments
File.write!(target_path, fmt.({:defmodule, tdm, [t_name, [{tdok, {:__block__, tbm, all_forms}}]]}, all_comments))

# 4. repoint external references and delete source files
IO.puts("written"); for {_s, f} <- src_files, do: File.rm!(f)
for {f, t} <- ext_text do
  new = Enum.reduce(sources, t, fn s, acc ->
    acc = Regex.replace(~r/\b#{Regex.escape(s)}\./, acc, t_mod <> ".")
    Regex.replace(~r/\b#{Regex.escape(s)}\b/, acc, t_mod)
  end)
  # wrappers' old names called remotely on the target
  new = Enum.reduce(wrappers, new, fn {{w, _}, {f2, _}}, acc ->
    if w == f2, do: acc, else: Regex.replace(~r/\b#{Regex.escape(t_mod)}\.#{Regex.escape(Atom.to_string(w))}\(/, acc, "#{t_mod}.#{f2}(")
  end)
  if new != t, do: File.write!(f, new)
end
IO.puts("merged #{inspect(sources)} into #{t_mod}; wrappers removed: #{inspect(Map.keys(wrappers))}")
