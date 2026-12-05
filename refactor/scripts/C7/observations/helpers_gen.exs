# usage: elixir helpers_gen.exs OUT_FILE  (reads obs/_helper_ops.txt and pressure rules)
[out] = System.argv()
base = "/private/tmp/claude-501/scratch/orig/packages/orbital_dynamics/lib/orbital_dynamics/validation/"
names = File.read!("/private/tmp/claude-501/scratch/obs/_helper_ops.txt") |> String.split("\n", trim: true)
rule_names = File.read!("/private/tmp/claude-501/scratch/obs/_rule_names.txt") |> String.split("\n", trim: true)
names = names -- rule_names

defmodule HG do
  def norm(ast) do
    {ast2, _} = Macro.prewalk(ast, {%{}, 0}, fn
      {name, _meta, ctx} = n, {m, i} when is_atom(name) and is_atom(ctx) ->
        case Map.fetch(m, name) do
          {:ok, id} -> {{:v, [], :"v#{id}"}, {m, i}}
          :error -> {{:v, [], :"v#{i}"}, {Map.put(m, name, i), i + 1}}
        end
      {a, _meta, c}, acc -> {{a, [], c}, acc}
      n, acc -> {n, acc}
    end)
    ast2
  end
end

files = Path.wildcard(base <> "artifact_observations/*.ex")
defs_by_file = for f <- files, into: %{} do
  {:ok, ast} = Code.string_to_quoted(File.read!(f))
  {_, defs} = Macro.prewalk(ast, [], fn
    {:defp, _, [{:when, _, [{n, _, a}, _]}, _]} = node, d -> {node, [{n, length(a), node} | d]}
    {:defp, _, [{n, _, a}, _]} = node, d when is_atom(n) -> {node, [{n, length(a || []), node} | d]}
    node, d -> {node, d}
  end)
  {f, Enum.reverse(defs)}
end

# global index name/arity -> [{file, [clauses]}]
index = for {f, defs} <- defs_by_file, reduce: %{} do
  acc -> Enum.reduce(Enum.group_by(defs, fn {n, a, _} -> {n, a} end, fn {_, _, node} -> node end), acc, fn {k, clauses}, acc -> Map.update(acc, k, [{f, clauses}], &(&1 ++ [{f, clauses}])) end)
end

calls = fn clauses ->
  clauses = Macro.prewalk(clauses, fn
    {:|>, _, [l, {f, m, args}]} when is_atom(f) -> {f, m, [l | args || []]}
    n -> n
  end)
  clauses = Macro.prewalk(clauses, fn {:|>, _, [l, {f, m, args}]} when is_atom(f) -> {f, m, [l | args || []]}; n -> n end)
  clauses = Macro.prewalk(clauses, fn {:|>, _, [l, {f, m, args}]} when is_atom(f) -> {f, m, [l | args || []]}; n -> n end)
  {_, c} = Macro.prewalk(clauses, MapSet.new(), fn
    {n, _, args} = node, acc when is_atom(n) and is_list(args) -> {node, MapSet.put(acc, {n, length(args)})}
    {:&, _, [{:/, _, [{n, _, ctx}, a]}]} = node, acc when is_atom(n) and is_atom(ctx) and is_integer(a) -> {node, MapSet.put(acc, {n, a})}
    node, acc -> {node, acc}
  end)
  c
end

skip = [:stringify_keys]
chosen = Agent.start_link(fn -> %{} end) |> elem(1)
queue = for n <- names, {{nm, ar}, _} <- index, Atom.to_string(nm) == n, do: {nm, ar}
loop = fn loop, [], seen -> seen
  loop, [{n, a} = k | rest], seen ->
    if MapSet.member?(seen, k) or n in skip or not Map.has_key?(index, k) do
      loop.(loop, rest, seen)
    else
      variants = index[k]
      norm_vs = variants |> Enum.map(fn {_f, cl} -> HG.norm(cl) end) |> Enum.uniq()
      if length(norm_vs) > 1, do: IO.puts("VARIANTS #{n}/#{a}: #{length(norm_vs)} distinct (#{length(variants)} files)")
      {_f, clauses} = hd(variants)
      Agent.update(chosen, &Map.put(&1, k, clauses))
      new = calls.(clauses) |> MapSet.to_list()
      loop.(loop, rest ++ new, MapSet.put(seen, k))
    end
end
seen = loop.(loop, queue, MapSet.new())
public = MapSet.new(queue)
chosen = Agent.get(chosen, & &1)
body = chosen |> Enum.sort_by(fn {{n, a}, _} -> {Atom.to_string(n), a} end) |> Enum.map(fn {k, clauses} ->
  pub? = MapSet.member?(public, k)
  clauses |> Enum.map(fn node ->
    s = Macro.to_string(node)
    if pub?, do: String.replace(s, ~r/^defp /, "def "), else: s
  end) |> Enum.join("\n\n")
end) |> Enum.join("\n\n")
File.write!(out, body <> "\n")
IO.puts("helpers: #{map_size(chosen)}, public: #{MapSet.size(public)}")
