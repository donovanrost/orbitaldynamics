# Usage: elixir analyze_timeline.exs <timeline.ex>
# Prints the precise local-call closure of normalize_activity/normalize_activities.
[path] = System.argv()
src = File.read!(path)
{:ok, ast} = Code.string_to_quoted(src, columns: true, token_metadata: true)
{:defmodule, _, [_, [do: {:__block__, _, forms}]]} = ast

defs =
  for {k, meta, [head | _] = args} <- forms, k in [:def, :defp], reduce: %{} do
    acc ->
      head = case head do {:when, _, [h | _]} -> h; h -> h end
      {name, _, a} = head
      arity = if is_list(a), do: length(a), else: 0
      # body AST = rest args
      Map.update(acc, {name, arity}, [{meta, args}], &(&1 ++ [{meta, args}]))
  end

local = MapSet.new(Map.keys(defs))

calls = fn args ->
  {_, acc} =
    Macro.prewalk(args, MapSet.new(), fn
      {:&, _, [{:/, _, [{name, _, nil}, arity]}]} = n, acc when is_atom(name) and is_integer(arity) ->
        {n, MapSet.put(acc, {name, arity})}
      {name, _, a} = n, acc when is_atom(name) and is_list(a) ->
        {n, MapSet.put(acc, {name, length(a)})}
      n, acc -> {n, acc}
    end)
  acc
end

# default args: def f(a, b \\ []) defines f/1 and f/2. Normalize by mapping calls to any arity of same name within range.
byname = Enum.group_by(Map.keys(defs), &elem(&1, 0), &elem(&1, 1))
resolve = fn {n, a} ->
  case Map.get(byname, n) do
    nil -> []
    arities -> Enum.filter(arities, &(&1 >= a or true)) |> Enum.filter(fn x -> x == a end) |> then(fn l -> if l == [], do: Enum.filter(arities, &(&1 > a)), else: l end) |> Enum.map(&{n, &1})
  end
end

closure = fn start ->
  walk = fn _w, [], seen -> seen
    walk, [h | t], seen ->
      if h in seen do
        walk.(walk, t, seen)
      else
        cs = (defs[h] || []) |> Enum.flat_map(fn {_, args} -> calls.(args) |> Enum.flat_map(resolve) end)
        walk.(walk, cs ++ t, MapSet.put(seen, h))
      end
  end
  walk.(walk, start, MapSet.new())
end

c = closure.([{:normalize_activity, 2}, {:normalize_activities, 2}])
IO.puts("closure size #{MapSet.size(c)} of #{MapSet.size(local)}")
c |> Enum.sort() |> Enum.each(fn {n, a} -> IO.puts("#{n}/#{a}") end)
