#!/usr/bin/env elixir
# G1: dump the file-level reference graph of a package's lib (or test) tree as TSV, for the
# Python analysis scripts. Same resolver as D4's campaign_split_check.
#
#   elixir refactor/scripts/G1/graph_dump.exs LIB_DIR [DEFS_LIB_DIR] > out.tsv
#
# Lines:  F <rel> <mod,mod,...>   one per file (defined modules)
#         E <from_rel> <to_rel> <line> <module>   reference from a file to a file defining the module
# With a second dir, references are resolved against modules defined in LIB_DIR plus that dir
# (used for tests: LIB_DIR=test tree, DEFS=lib tree).
defmodule Dump do
  def main([lib | rest]) do
    defs_lib = List.first(rest)
    files = Path.wildcard(Path.join(lib, "**/*.{ex,exs}")) |> Enum.sort()
    parsed = Enum.map(files, &parse(&1, lib))
    extra =
      if defs_lib do
        Path.wildcard(Path.join(defs_lib, "**/*.ex")) |> Enum.sort() |> Enum.map(&parse(&1, defs_lib))
      else
        []
      end
    prefix = fn p -> if defs_lib, do: p, else: p end
    defs = for {rel, defined, _} <- parsed, m <- defined, into: %{}, do: {m, rel}
    defs2 = for {rel, defined, _} <- extra, m <- defined, into: %{}, do: {m, "LIB:" <> rel}
    defs = Map.merge(defs2, defs)
    for {rel, defined, _} <- parsed do
      IO.puts(Enum.join(["F", prefix.(rel), Enum.map_join(defined, ",", &inspect/1)], "\t"))
    end
    for {rel, defined, _} <- extra do
      IO.puts(Enum.join(["F", "LIB:" <> rel, Enum.map_join(defined, ",", &inspect/1)], "\t"))
    end
    all = if defs_lib, do: parsed, else: parsed
    seen = MapSet.new()
    Enum.reduce(all, seen, fn {rel, _d, refs}, seen ->
      Enum.reduce(refs, seen, fn {mod, line}, seen ->
        dest = defs[mod]
        key = {rel, dest, line}
        if dest != nil and dest != rel and not MapSet.member?(seen, key) do
          IO.puts(Enum.join(["E", rel, dest, to_string(line), inspect(mod)], "\t"))
          MapSet.put(seen, key)
        else
          seen
        end
      end)
    end)
    if defs_lib do
      # lib-internal edges too
      Enum.reduce(extra, MapSet.new(), fn {rel, _d, refs}, seen ->
        Enum.reduce(refs, seen, fn {mod, line}, seen ->
          dest = defs2[mod]
          key = {rel, dest, line}
          if dest != nil and dest != "LIB:" <> rel and not MapSet.member?(seen, key) do
            IO.puts(Enum.join(["E", "LIB:" <> rel, dest, to_string(line), inspect(mod)], "\t"))
            MapSet.put(seen, key)
          else
            seen
          end
        end)
      end)
    end
  end

  # -> {relative path, [defined modules], [{referenced module, line}]}
  defp parse(file, lib) do
    rel = Path.relative_to(file, lib)
    {:ok, ast0} = Code.string_to_quoted(File.read!(file), columns: false)
    {ast, defined} = expand_modules(ast0)
    aliases = collect_aliases(ast)

    {_, refs} =
      Macro.prewalk(ast, [], fn
        {:alias, _, _} = node, acc -> {skip_alias(node), acc}
        {:__aliases__, meta, parts} = node, acc when is_list(parts) ->
          case resolve(parts, aliases) do
            nil -> {node, acc}
            mod -> {node, [{mod, meta[:line]} | acc]}
          end
        node, acc -> {node, acc}
      end)

    # alias/multi-alias lines count as references too (the alias targets)
    alias_refs = alias_targets(ast)
    {rel, defined, Enum.reverse(refs) ++ alias_refs}
  end

  defp skip_alias(_node), do: {:__block__, [], []}

  # Resolves `__MODULE__` (including `alias __MODULE__.Foo`) to the enclosing module and returns
  # every defined module with its full (nested) name. D4's checker missed these references.
  defp expand_modules(ast) do
    {ast2, {_stack, defined}} =
      Macro.traverse(
        ast,
        {[], []},
        fn
          {:defmodule, meta, [{:__aliases__, am, parts} | rest]}, {stack, defined} ->
            parts = subst_parts(parts, stack)
            full = if stack == [], do: parts, else: hd(stack) ++ parts
            mod = Module.concat(full)
            {{:defmodule, meta, [{:__aliases__, am, parts} | rest]}, {[full | stack], [mod | defined]}}

          {:__MODULE__, meta, ctx}, {stack, _} = acc when is_atom(ctx) ->
            case stack do
              [cur | _] -> {{:__aliases__, meta, cur}, acc}
              [] -> {{:__MODULE__, meta, ctx}, acc}
            end

          {:__aliases__, meta, [{:__MODULE__, _, ctx} | rest]}, {stack, _} = acc when is_atom(ctx) ->
            case stack do
              [cur | _] -> {{:__aliases__, meta, cur ++ rest}, acc}
              [] -> {{:__aliases__, meta, rest}, acc}
            end

          node, acc ->
            {node, acc}
        end,
        fn
          {:defmodule, _, _} = node, {[_ | stack], defined} -> {node, {stack, defined}}
          node, acc -> {node, acc}
        end
      )

    {ast2, Enum.reverse(defined)}
  end

  defp subst_parts([{:__MODULE__, _, ctx} | rest], [cur | _]) when is_atom(ctx), do: cur ++ rest
  defp subst_parts(parts, _stack), do: parts

  # file-wide alias table: last segment (or `as:`) -> full module parts
  defp collect_aliases(ast) do
    {_, acc} =
      Macro.prewalk(ast, %{}, fn
        {:alias, _, args} = n, acc -> {n, Enum.reduce(expand_alias(args), acc, fn {k, v}, a -> Map.put(a, k, v) end)}
        n, acc -> {n, acc}
      end)

    acc
  end

  defp alias_targets(ast) do
    {_, acc} =
      Macro.prewalk(ast, [], fn
        {:alias, meta, args} = n, acc ->
          mods = for {_k, parts} <- expand_alias(args), do: {Module.concat(parts), meta[:line]}
          {n, mods ++ acc}
        n, acc -> {n, acc}
      end)
    acc
  end

  defp expand_alias(args) do
    args |> expand_alias_raw() |> Enum.filter(fn {_k, parts} -> Enum.all?(parts, &is_atom/1) end)
  end

  defp expand_alias_raw([{:__aliases__, _, parts}]), do: [{List.last(parts), parts}]
  defp expand_alias_raw([{:__aliases__, _, parts}, opts]) when is_list(opts) do
    case Keyword.get(opts, :as) do
      {:__aliases__, _, [as]} -> [{as, parts}]
      _ -> [{List.last(parts), parts}]
    end
  end
  defp expand_alias_raw([{{:., _, [{:__aliases__, _, base}, :{}]}, _, subs}]) do
    for {:__aliases__, _, sub} <- subs, do: {List.last(sub), base ++ sub}
  end
  defp expand_alias_raw(_), do: []

  defp resolve([first | rest] = parts, aliases) do
    cond do
      not Enum.all?(parts, &is_atom/1) -> nil
      Map.has_key?(aliases, first) -> Module.concat(aliases[first] ++ rest)
      true -> Module.concat(parts)
    end
  end
end

Dump.main(System.argv())
