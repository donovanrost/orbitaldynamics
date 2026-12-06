# Lists remote calls whose arguments are named-function captures (callback threading).
files = Path.wildcard("packages/orbital_planning/lib/**/*.ex") ++ Path.wildcard("packages/orbital_dynamics/lib/**/*.ex")
rows =
  for f <- files, src = File.read!(f), {:ok, ast} = Code.string_to_quoted(src, columns: true), reduce: [] do
    acc ->
      {_, found} = Macro.prewalk(ast, acc, fn
        {{:., _, [{:__aliases__, _, mod}, fun]}, meta, args} = n, a when is_list(args) and is_atom(fun) ->
          caps = args |> Enum.with_index() |> Enum.flat_map(fn
            {{:&, _, [{:/, _, [{{:., _, [{:__aliases__, _, cm}, cf]}, _, _}, ar]}]}, i} -> [{i, "#{Enum.join(cm, ".")}.#{cf}/#{ar}"}]
            {{:&, _, [{:/, _, [{cf, _, ctx}, ar]}]}, i} when is_atom(cf) and is_atom(ctx) -> [{i, "local:#{cf}/#{ar}"}]
            _ -> [] end)
          if caps == [], do: {n, a}, else: {n, [{f, meta[:line], Enum.join(mod, "."), fun, length(args), caps} | a]}
        n, a -> {n, a}
      end)
      found
  end
rows
|> Enum.reject(fn {_, _, m, _, _, caps} -> m in ["Enum", "Map", "Stream", "Task"] or Enum.all?(caps, fn {_, c} -> String.starts_with?(c, "Enum.") end) end)
|> Enum.group_by(fn {_, _, m, f, a, _} -> {m, f, a} end)
|> Enum.sort()
|> Enum.each(fn {{m, f, a}, rs} ->
  IO.puts("#{m}.#{f}/#{a}  sites=#{length(rs)} caps=#{inspect(rs |> Enum.flat_map(fn {_, _, _, _, _, c} -> c end) |> Enum.uniq() |> Enum.sort())}")
end)
