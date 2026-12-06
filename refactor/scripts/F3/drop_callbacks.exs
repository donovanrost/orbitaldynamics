# F3 step 2: eliminate function-valued parameters (callback threading) for Timeline-owned callees.
# For each call `Callee.f(args...)` where an argument is a named capture (`&Mod.fun/n` or `&local/n`),
# the parameter is dropped from the callee and its call sites, and `param.(x)` becomes `Mod.fun(x)`.
# Usage (repo root): elixir refactor/scripts/F3/drop_callbacks.exs [--dry]
dry? = "--dry" in System.argv()
files = Path.wildcard("packages/orbital_planning/lib/**/*.ex") ++ Path.wildcard("packages/orbital_dynamics/lib/**/*.ex")
opts = [literal_encoder: &{:ok, {:__block__, &2, [&1]}}, token_metadata: true, unescape: false, columns: true, emit_warnings: false]

parse = fn f ->
  {ast, comments} = Code.string_to_quoted_with_comments!(File.read!(f), opts)
  {ast, comments}
end
parsed = for f <- files, into: %{}, do: {f, parse.(f)}

parts_of = fn {:__aliases__, _, p} -> p end
module_of = fn ast ->
  {_, m} = Macro.prewalk(ast, nil, fn
    {:defmodule, _, [{:__aliases__, _, p} | _]} = n, nil -> {n, p}
    n, a -> {n, a} end)
  m
end
alias_map = fn ast ->
  {_, acc} = Macro.prewalk(ast, %{}, fn
    {:alias, _, [{:__aliases__, _, p}]} = n, a -> {n, Map.put(a, List.last(p), p)}
    {:alias, _, [{:__aliases__, _, p}, [{{:__block__, _, [:as]}, {:__aliases__, _, [as]}}]]} = n, a -> {n, Map.put(a, as, p)}
    {:alias, _, [{{:., _, [{:__aliases__, _, base}, :{}]}, _, subs}]} = n, a ->
      {n, Enum.reduce(subs, a, fn {:__aliases__, _, s}, acc -> Map.put(acc, List.last(s), base ++ s) end)}
    n, a -> {n, a} end)
  acc
end
resolve_alias = fn p, amap -> case Map.fetch(amap, hd(p)) do {:ok, full} -> full ++ tl(p); :error -> p end end

in_scope? = fn mod ->
  match?([:OrbitalDynamics, :Timeline | _], mod) and List.last(mod) != :Checks or
    match?([:OrbitalDynamics, :Activity, :Lifecycle | _], mod)
end

info = for {f, {ast, _}} <- parsed, into: %{}, do: {f, %{mod: module_of.(ast), amap: alias_map.(ast)}}

# collect capture call sites (remote calls, local calls and piped calls)
cap_args = fn args, start, me, amap ->
  args |> Enum.with_index(start) |> Enum.flat_map(fn
    {{:&, _, [{:/, _, [{{:., _, [{:__aliases__, _, cm}, cf]}, _, _}, {:__block__, _, [ar]}]}]}, i} -> [{i, {resolve_alias.(cm, amap), cf, ar}}]
    {{:&, _, [{:/, _, [{cf, _, ctx}, {:__block__, _, [ar]}]}]}, i} when is_atom(cf) and is_atom(ctx) -> [{i, {me, cf, ar}}]
    _ -> []
  end)
end
local_skip = Map.new([:apply, :def, :defp, :fn, :for, :with, :case, :if, :unless, :cond, :raise, :=, :|>, :&, :., :__block__, :{}, :%{}, :@, :when, :->, :<<>>], &{&1, true})

sites =
  for {f, {ast, _}} <- parsed, reduce: [] do
    acc ->
      %{mod: me, amap: amap} = info[f]
      {_, found} = Macro.prewalk(ast, [], fn
        {:|>, _, [_lhs, {{:., _, [{:__aliases__, _, p}, fun]}, fm, args}]} = n, a when is_list(args) and is_atom(fun) ->
          callee = resolve_alias.(p, amap)
          caps = cap_args.(args, 1, me, amap)
          a = [{:skip, fm[:line], fm[:column]} | a]
          if caps != [] and in_scope?.(callee), do: {n, [{callee, fun, length(args) + 1, caps} | a]}, else: {n, a}
        {:|>, _, [_lhs, {fun, fm, args}]} = n, a when is_atom(fun) and is_list(args) and not is_map_key(local_skip, fun) ->
          caps = cap_args.(args, 1, me, amap)
          a = [{:skip, fm[:line], fm[:column]} | a]
          if caps != [] and in_scope?.(me), do: {n, [{me, fun, length(args) + 1, caps} | a]}, else: {n, a}
        {{:., _, [{:__aliases__, _, p}, fun]}, m, args} = n, a when is_list(args) and is_atom(fun) ->
          callee = resolve_alias.(p, amap)
          caps = cap_args.(args, 0, me, amap)
          if {:skip, m[:line], m[:column]} in a or caps == [] or not in_scope?.(callee), do: {n, a}, else: {n, [{callee, fun, length(args), caps} | a]}
        {fun, m, args} = n, a when is_atom(fun) and is_list(args) and args != [] and not is_map_key(local_skip, fun) ->
          caps = cap_args.(args, 0, me, amap)
          if {:skip, m[:line], m[:column]} in a or caps == [] or not in_scope?.(me), do: {n, a}, else: {n, [{me, fun, length(args), caps} | a]}
        n, a -> {n, a}
      end)
      Enum.reject(found, &match?({:skip, _, _}, &1)) ++ acc
  end
sites = Enum.reject(sites, &match?({:skip, _, _}, &1))

targets =
  Enum.reduce(sites, %{}, fn {callee, fun, ar, caps}, acc ->
    Enum.reduce(caps, acc, fn {pos, c}, acc2 ->
      Map.update(acc2, {callee, fun, ar}, %{pos => [c]}, fn m -> Map.update(m, pos, [c], &[c | &1]) end)
    end)
  end)
  |> Enum.map(fn {k, m} -> {k, Map.new(m, fn {p, cs} -> {p, Enum.uniq(cs)} end)} end)
  |> Map.new()

conflicts = for {k, m} <- targets, {p, cs} <- m, length(cs) > 1, do: {k, p, cs}
if conflicts != [], do: IO.puts("CONFLICTS (skipped): #{inspect(conflicts)}")
targets = for {k, m} <- targets, into: %{}, do: {k, for({p, [c]} <- m, into: %{}, do: {p, c})}
targets = for {k, m} <- targets, m != %{}, into: %{}, do: {k, m}
IO.puts("targets: #{map_size(targets)}")

need_public = for {_, m} <- targets, {_, {cm, cf, ca}} <- m, into: MapSet.new(), do: {cm, cf, ca}

cap_call = fn {cm, cf, _ca}, args -> {{:., [], [{:__aliases__, [], cm}, cf]}, [], args} end
cap_expr = fn {cm, cf, ca} -> {:&, [], [{:/, [], [{{:., [], [{:__aliases__, [], cm}, cf]}, [no_parens: true], []}, ca]}]} end

drop_at = fn args, positions -> args |> Enum.with_index() |> Enum.reject(fn {_, i} -> i in positions end) |> Enum.map(&elem(&1, 0)) end

transform = fn f, ast ->
  %{mod: me, amap: amap} = info[f]
  # Pass 1: rewrite heads of target functions and their bodies.
  rewrite_def = fn {kind, dm, [head, body]} = node ->
    {h, guard} = case head do {:when, wm, [h, g]} -> {h, {wm, g}}; h -> {h, nil} end
    {fname, hm, hargs} = h
    hargs = hargs || []
    key = {me, fname, length(hargs)}
    case targets[key] do
      nil -> node
      posmap ->
        positions = Map.keys(posmap)
        vars = for p <- positions, {v, _, ctx} = Enum.at(hargs, p), is_atom(v) and is_atom(ctx), into: %{}, do: {v, posmap[p]}
        new_h = {fname, hm, drop_at.(hargs, positions)}
        new_head = if guard, do: {:when, elem(guard, 0), [new_h, elem(guard, 1)]}, else: new_h
        new_body =
          Macro.prewalk(body, fn
            {{:., _, [{v, _, ctx}]}, _m, cargs} when is_atom(v) and is_atom(ctx) and is_map_key(vars, v) -> cap_call.(vars[v], cargs)
            {v, _, ctx} when is_atom(v) and is_atom(ctx) and is_map_key(vars, v) -> cap_expr.(vars[v])
            n -> n
          end)
        {kind, dm, [new_head, new_body]}
    end
  end
  ast = Macro.prewalk(ast, fn
    {k, _, [_, _]} = n when k in [:def, :defp] -> rewrite_def.(n)
    n -> n
  end)
  # Pass 2: drop arguments at call sites (pipe aware; positions of piped calls are shifted by one).
  drop_piped = fn args, posmap -> drop_at.(args, Enum.map(Map.keys(posmap), &(&1 - 1))) end
  Macro.prewalk(ast, fn
    {:|>, pm, [lhs, {{:., dm, [{:__aliases__, am, p}, fun]}, m, args}]} = n when is_list(args) and is_atom(fun) ->
      case targets[{resolve_alias.(p, amap), fun, length(args) + 1}] do
        nil -> n
        posmap -> {:|>, pm, [lhs, {{:., dm, [{:__aliases__, am, p}, fun]}, [{:f3_done, true} | m], drop_piped.(args, posmap)}]}
      end
    {:|>, pm, [lhs, {fun, m, args}]} = n when is_atom(fun) and is_list(args) and fun not in [:., :&, :=] ->
      case targets[{me, fun, length(args) + 1}] do
        nil -> n
        posmap -> {:|>, pm, [lhs, {fun, [{:f3_done, true} | m], drop_piped.(args, posmap)}]}
      end
    {{:., dm, [{:__aliases__, am, p}, fun]}, m, args} = n when is_list(args) and is_atom(fun) ->
      case not Keyword.get(m, :f3_done, false) && targets[{resolve_alias.(p, amap), fun, length(args)}] do
        false -> n
        nil -> n
        posmap -> {{:., dm, [{:__aliases__, am, p}, fun]}, m, drop_at.(args, Map.keys(posmap))}
      end
    {fun, m, args} = n when is_atom(fun) and is_list(args) and fun not in [:def, :defp, :defmodule, :alias, :@] ->
      case not Keyword.get(m, :f3_done, false) && targets[{me, fun, length(args)}] do
        false -> n
        nil -> n
        posmap -> {fun, m, drop_at.(args, Map.keys(posmap))}
      end
    n -> n
  end)
end

# Pass 3: make needed local functions public.
publicize = fn f, ast ->
  me = info[f].mod
  needed = for {cm, cf, ca} <- need_public, cm == me, into: MapSet.new(), do: {cf, ca}
  if MapSet.size(needed) == 0 do
    ast
  else
    {:defmodule, dm, [name, [{dok, {:__block__, bm, forms}}]]} = ast
    {forms, _} =
      Enum.flat_map_reduce(forms, MapSet.new(), fn
        {:defp, m, [head, body]} = n, seen ->
          h = case head do {:when, _, [h, _]} -> h; h -> h end
          {fname, _, hargs} = h
          key = {fname, length(hargs || [])}
          if key in needed do
            pre = if key in seen, do: [], else: [{:@, [], [{:doc, [], [{:__block__, [], [false]}]}]}]
            {pre ++ [{:def, m, [head, body]}], MapSet.put(seen, key)}
          else
            {[n], seen}
          end
        n, seen -> {[n], seen}
      end)
    {:defmodule, dm, [name, [{dok, {:__block__, bm, forms}}]]}
  end
end

changed = for {f, {ast, comments}} <- parsed do
  new = ast |> then(&transform.(f, &1)) |> then(&publicize.(f, &1))
  if new == ast, do: nil, else: {f, new, comments}
end |> Enum.reject(&is_nil/1)

for {f, new, comments} <- changed do
  doc = Code.quoted_to_algebra(new, comments: comments, escape: false) |> Inspect.Algebra.format(98) |> IO.iodata_to_binary()
  if dry?, do: IO.puts("would write #{f}"), else: File.write!(f, doc <> "\n")
end
IO.puts("files changed: #{length(changed)}")
