defmodule T do
  @moduledoc false
  def unpipe(ast) do
    Macro.prewalk(ast, fn
      {:|>, _, [l, {f, m, args}]} when is_atom(f) -> {f, m, [l | args || []]}
      {:|>, _, [l, {{:., _, _} = d, m, args}]} -> {d, m, [l | args || []]}
      n -> n
    end)
    |> then(fn a -> if contains_pipe?(a), do: unpipe(a), else: a end)
  end
  defp contains_pipe?(a) do
    {_, f} = Macro.prewalk(a, false, fn {:|>, _, _} = n, _ -> {n, true}; n, acc -> {n, acc} end)
    f
  end

  # internal expr: {:path, base, segs} | {:op, name, args} | {:lit, v} | {:unknown, str}
  def tr({:artifact, _, nil}, _env), do: {:path, :root, []}
  def tr({:@, _, [{name, _, nil}]}, _env) do
    case Map.fetch(Process.get(:attrs, %{}), name) do
      {:ok, v} -> {:lit, v}
      :error -> {:unknown, "@#{name}"}
    end
  end
  def tr({v, _, ctx}, env) when is_atom(v) and is_atom(ctx) do
    case Map.fetch(env, v) do
      {:ok, e} -> e
      :error -> {:unknown, "var #{v}"}
    end
  end
  def tr(l, _) when is_binary(l) or is_number(l) or is_boolean(l) or is_nil(l), do: {:lit, l}
  def tr({:%{}, _, []}, _), do: {:lit, %{}}
  def tr([], _), do: {:lit, []}
  def tr(l, env) when is_list(l) do
    if Enum.all?(l, &(is_binary(&1) or is_number(&1) or is_boolean(&1))), do: {:lit, l}, else: {:op, "list", Enum.map(l, &tr(&1, env))}
  end
  def tr({{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [a, k]}, env), do: get(tr(a, env), tr(k, env))
  def tr({{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [a, k, d]}, env), do: {:op, "get_default", [tr(a, env), tr(k, env), tr(d, env)]}
  def tr({:get_in, _, [a, ks]}, env) when is_list(ks) do
    Enum.reduce(ks, tr(a, env), fn k, acc -> get(acc, tr(k, env)) end)
  end
  def tr({{:., _, [Access, :get]}, _, [a, k]}, env), do: get(tr(a, env), tr(k, env))
  def tr({:||, _, [a, b]}, env), do: {:op, "or", [tr(a, env), tr(b, env)]}
  def tr({:in, _, [a, b]}, env), do: {:op, "member", [tr(a, env), tr(b, env)]}
  def tr({:length, _, [a]}, env), do: {:op, "length", [tr(a, env)]}
  def tr({:if, _, [c, [do: x]]}, env), do: {:op, "if", [tr(c, env), tr(x, env), {:lit, nil}]}
  def tr({:>, _, [a, b]}, env), do: {:op, "gt", [tr(a, env), tr(b, env)]}
  def tr({:==, _, [a, b]}, env), do: {:op, "eq", [tr(a, env), tr(b, env)]}
  def tr({:!=, _, [a, b]}, env), do: {:op, "neq", [tr(a, env), tr(b, env)]}
  def tr({:map_size, _, [a]}, env), do: {:op, "map_size", [tr(a, env)]}
  def tr({:not, _, [a]}, env), do: {:op, "not", [tr(a, env)]}

  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :reject]}, _, [a, {:&, _, [{:/, _, [{:is_nil, _, _}, 1]}]}]}, env), do: {:op, "reject_nil", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :filter]}, _, [a, {:&, _, [{:/, _, [{:is_binary, _, _}, 1]}]}]}, env), do: {:op, "only_binaries", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :filter]}, _, [a, {:&, _, [{:/, _, [{:is_number, _, _}, 1]}]}]}, env), do: {:op, "only_numbers", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :filter]}, _, [a, {:&, _, [{:is_map, _, _}]}]}, env), do: tr(a, env)


  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [a, {:&, _, [{{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [{:&, _, [1]}, k]}]}]}, env) when is_binary(k), do: {:op, "pluck", [tr(a, env), {:lit, k}]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [a, {:&, _, [{:count, _, [{:&, _, [1]}, k]}]}]}, env) when is_binary(k), do: {:op, "pluck_count", [tr(a, env), {:lit, k}]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [a, {:&, _, [{:==, _, [{{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [{:&, _, [1]}, k]}, true]}]}]}, env) when is_binary(k), do: {:op, "pluck_eq", [tr(a, env), {:lit, k}, {:lit, true}]}
  def tr({:if, _, [c, [do: x, else: y]]}, env), do: {:op, "if", [tr(c, env), tr(x, env), tr(y, env)]}
  def tr({:+, _, [a, b]}, env), do: {:op, "add", [tr(a, env), tr(b, env)]}
  def tr({:case, _, [{:get_in, _, [_, _]} = g, [do: [{:->, _, [[{:when, _, [{:value, _, _}, {:is_binary, _, _}]}], {{:., _, [{:__aliases__, _, [:String]}, :length]}, _, _}]}, {:->, _, [[{:_value, _, _}], 0]}]]]}, env), do: {:op, "string_length", [tr(g, env)]}


  def tr({:stringify_keys, _, [a]}, env), do: tr(a, env)
  def tr({:then, _, [x, {:&, _, [{:if, _, [{:is_map, _, [{:&, _, [1]}]}, [do: {{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [{:&, _, [1]}, k]}]]}]}]}, env) when is_binary(k), do: {:op, "field_of", [tr(x, env), {:lit, k}]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :count]}, _, [a, {:fn, _, [{:->, _, [[{:row, _, _}], {:__block__, _, [{:=, _, [{:value, _, _}, {{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [{:row, _, _}, k]}]}, {:and, _, [{:is_number, _, _}, {:>, _, [{:value, _, _}, 0]}]}]}]}]}]}, env) when is_binary(k), do: {:op, "pred_count", [tr(a, env), {:lit, %{"positive" => k}}]}


  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [a, {:&, _, [{:/, _, [{:stringify_keys, _, _}, 1]}]}]}, env), do: tr(a, env)


  def tr({:or, _, [a, b]}, env), do: {:op, "bor", [tr(a, env), tr(b, env)]}
  def tr({:and, _, [a, b]}, env), do: {:op, "band", [tr(a, env), tr(b, env)]}
  def tr({:<, _, [a, b]}, env), do: {:op, "lt", [tr(a, env), tr(b, env)]}
  def tr({:>=, _, [a, b]}, env), do: {:op, "gte", [tr(a, env), tr(b, env)]}
  def tr({:-, _, [a, b]}, env), do: {:op, "sub", [tr(a, env), tr(b, env)]}

  # --- predicate patterns ---
  def pred(f) do
    case f do
      {:&, _, [body]} -> pbody(body)
      _ -> :error
    end
  end
  defp row({:&, _, [1]}), do: true
  defp row(_), do: false
  defp getk({{:., _, [Access, :get]}, _, [r, k]}) when is_binary(k), do: if(row(r), do: {:ok, k, nil}, else: :error)
  defp getk({{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [r, k]}) when is_binary(k), do: if(row(r), do: {:ok, k, nil}, else: :error)
  defp getk({{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [r, k, d]}) when is_binary(k), do: if(row(r), do: {:ok, k, d}, else: :error)
  defp getk(_), do: :error
  defp pbody({:==, _, [a, v]}) do
    case getk(a) do {:ok, k, _} when is_binary(v) or is_number(v) or is_boolean(v) or is_nil(v) -> {:ok, %{"eq" => [k, v]}}; _ -> :error end
  end
  defp pbody({:!=, _, [a, v]}) do
    case getk(a) do {:ok, k, _} when is_binary(v) or is_number(v) or is_boolean(v) or is_nil(v) -> {:ok, %{"ne" => [k, v]}}; _ -> :error end
  end
  defp pbody({:>, _, [a, v]}) when is_number(v) do
    case getk(a) do {:ok, k, d} -> {:ok, %{"gt" => [k, v, d]}}; _ -> :error end
  end
  defp pbody({{:., _, [{:__aliases__, _, [:Map]}, :has_key?]}, _, [r, k]}) when is_binary(k), do: if(row(r), do: {:ok, %{"has_key" => k}}, else: :error)
  defp pbody({:list_value?, _, [r, k, v]}) when is_binary(k) and is_binary(v), do: if(row(r), do: {:ok, %{"list_has" => [k, v]}}, else: :error)
  defp pbody({:availability_value?, _, [r, v]}) when is_binary(v), do: if(row(r), do: {:ok, %{"or" => [%{"eq" => ["availability", v]}, %{"eq" => ["status", v]}]}}, else: :error)
  defp pbody({:positive_number?, _, [x]}) do
    case getk(x) do {:ok, k, _} -> {:ok, %{"positive" => k}}; _ -> :error end
  end
  defp pbody({:or, _, [a, b]}) do
    with {:ok, pa} <- pbody(a), {:ok, pb} <- pbody(b), do: {:ok, %{"or" => [pa, pb]}}
  end
  defp pbody({:and, _, [a, b]}) do
    with {:ok, pa} <- pbody(a), {:ok, pb} <- pbody(b), do: {:ok, %{"and" => [pa, pb]}}
  end
  defp pbody({:/, _, [{name, _, nil}, 1]}) when is_atom(name), do: :error
  defp pbody(_), do: :error

  def tr({{:., _, [{:__aliases__, _, [:Enum]}, fun]}, _, [a, {:&, _, [{:/, _, [{h, _, nil}, 1]}]}]}, env) when fun in [:count, :filter, :reject, :find] and h not in [:is_nil, :is_map, :is_binary, :is_number] do
    {:op, "named_" <> Atom.to_string(fun), [tr(a, env), {:lit, Atom.to_string(h)}]}
  end
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, fun]}, _, [a, f]}, env) when fun in [:count, :filter, :reject, :find] do
    case pred(f) do
      {:ok, p} -> {:op, "pred_" <> Atom.to_string(fun), [tr(a, env), {:lit, p}]}
      :error -> {:unknown, "Enum.#{fun} " <> Macro.to_string(f)}
    end
  end
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :max]}, _, [{{:., _, [{:__aliases__, _, [:Enum]}, :filter]}, _, [{{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [rows, {:&, _, [{{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [{:&, _, [1]}, k]}]}]}, {:&, _, [{:/, _, [{:is_number, _, _}, 1]}]}]}, {:fn, _, [{:->, _, [[], 0]}]}]}, env) do
    {:op, "max_number", [tr(rows, env), {:lit, k}]}
  end
  def tr({{:., _, [{:__aliases__, _, [:List]}, :last]}, _, [a]}, env), do: {:op, "last", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:List]}, :last]}, _, [a, d]}, env), do: {:op, "last", [tr(a, env), tr(d, env)]}
  def tr({{:., _, [{:__aliases__, _, [:List]}, :first]}, _, [a]}, env), do: {:op, "first", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:List]}, :wrap]}, _, [a]}, env), do: {:op, "wrap", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Map]}, :keys]}, _, [a]}, env), do: {:op, "keys", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Map]}, :values]}, _, [a]}, env), do: {:op, "values", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Map]}, :drop]}, _, [a, ks]}, env), do: {:op, "drop", [tr(a, env), tr(ks, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :frequencies]}, _, [a]}, env), do: {:op, "frequencies", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [a, {:&, _, [{{:., _, [Access, :get]}, _, [{:&, _, [1]}, k]}]}]}, env) when is_binary(k), do: {:op, "pluck", [tr(a, env), {:lit, k}]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [a, {:&, _, [{:get_in, _, [{:&, _, [1]}, ks]}]}]}, env) when is_list(ks), do: {:op, "pluck_path", [tr(a, env), {:lit, ks}]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [a, {:&, _, [{:||, _, [x, y]}]}]}, env) do
    with {:ok, k1, _} <- getk(x), {:ok, k2, _} <- getk(y), do: {:op, "pluck_first_of", [tr(a, env), {:lit, [k1, k2]}]}, else: (_ -> {:unknown, "Enum.map ||"})
  end
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :flat_map]}, _, [a, {:&, _, [{:map_rows, _, [{:&, _, [1]}, k]}]}]}, env), do: {:op, "flat_map_rows", [tr(a, env), {:lit, k}]}

  # --- extra patterns ---
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :join]}, _, [a, sep]}, env), do: {:op, "join", [tr(a, env), tr(sep, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :sort]}, _, [a]}, env), do: {:op, "sort", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :uniq]}, _, [a]}, env), do: {:op, "uniq", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :sum]}, _, [a]}, env), do: {:op, "sum", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :count]}, _, [a]}, env), do: {:op, "length", [tr(a, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :at]}, _, [a, i]}, env), do: {:op, "at", [tr(a, env), tr(i, env)]}
  def tr({{:., _, [{:__aliases__, _, [:List]}, :first]}, _, [a, d]}, env), do: {:op, "first", [tr(a, env), tr(d, env)]}
  def tr({{:., _, [{:__aliases__, _, [:Enum]}, :flat_map]}, _, [a, f]}, env) do
    case cap(f) do
      {:list_values, k} -> {:op, "flat_list_values", [tr(a, env), {:lit, k}]}
      {:wrap_get, k} -> {:op, "flat_wrap", [tr(a, env), {:lit, k}]}
      _ -> {:unknown, "Enum.flat_map " <> Macro.to_string(f)}
    end
  end

  defp cap({:&, _, [{:/, _, _}]}), do: :other
  defp cap({:&, _, [{{:., _, [Access, :get]}, _, _}]}), do: :other
  defp cap({:&, _, [body]}) do
    case body do
      {:list_values, _, [{:&, _, [1]}, k]} when is_binary(k) -> {:list_values, k}
      {:count, _, [{:&, _, [1]}, k]} when is_binary(k) -> {:count, k}
      {{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [{:&, _, [1]}, k]} when is_binary(k) -> {:get, k}
      {{:., _, [{:__aliases__, _, [:List]}, :wrap]}, _, [{{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [{:&, _, [1]}, k]}]} -> {:wrap_get, k}
      {:==, _, [{{:., _, [Access, :get]}, _, [{:&, _, [1]}, k]}, v]} when is_binary(k) -> {:eq, k, v}
      {:==, _, [{{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [{:&, _, [1]}, k]}, v]} when is_binary(k) -> {:eq, k, v}
      {{:., _, [{:__aliases__, _, [:Map]}, :has_key?]}, _, [{:&, _, [1]}, k]} -> {:has_key, k}
      _ -> :other
    end
  end
  defp cap(_), do: :other



  def tr({:&, _, [_]} = f, _env) do
    case pred(f) do
      {:ok, p} -> {:op, "fn", [{:lit, p}]}
      :error -> {:unknown, Macro.to_string(f)}
    end
  end
  def tr({:fn, _, [{:->, _, [[{:_row, _, _}], true]}]}, _env), do: {:op, "fn", [{:lit, %{"always" => true}}]}

  def tr({name, _, args} = ast, env) when is_atom(name) and is_list(args) do
    if name in [:%{}, :{}, :fn, :&, :=, :__block__, :case, :cond, :with, :for] or Macro.operator?(name, length(args)) do
      {:unknown, Macro.to_string(ast)}
    else
      {:op, Atom.to_string(name), Enum.map(args, &tr(&1, env))}
    end
  end
  def tr(ast, _), do: {:unknown, Macro.to_string(ast)}

  defp get({:path, b, segs}, {:lit, k}) when is_binary(k), do: {:path, b, segs ++ [k]}
  defp get(a, k), do: {:op, "get", [a, k]}

  def unknowns(e, acc \\ [])
  def unknowns({:unknown, s}, acc), do: [s | acc]
  def unknowns({:op, _, args}, acc), do: Enum.reduce(args, acc, &unknowns/2)
  def unknowns(_, acc), do: acc
  def ops({:op, n, args}, acc), do: Enum.reduce(args, MapSet.put(acc, n), &ops/2)
  def ops(_, acc), do: acc
end

defmodule Run do
  def builders(file) do
    {:ok, ast} = Code.string_to_quoted(File.read!(file))
    ast = T.unpipe(ast)
    {_, attrs} = Macro.prewalk(ast, %{}, fn
      {:@, _, [{n, _, [v]}]} = node, acc when is_binary(v) or is_number(v) or is_boolean(v) -> {node, Map.put(acc, n, v)}
      node, acc -> {node, acc}
    end)
    Process.put(:attrs, attrs)
    {_, defs} = Macro.prewalk(ast, [], fn
      {:def, _, [{n, _, [_]}, [do: body]]} = node, acc when n in [:build, :build_model, :build_provider] -> {node, [{n, body} | acc]}
      node, acc -> {node, acc}
    end)
    defs
  end

  def eval_builder(body) do
    stmts = case body do {:__block__, _, s} -> s; s -> [s] end
    {env, last} = Enum.reduce(Enum.drop(stmts, -1), {%{artifact: {:path, :root, []}}, nil}, fn
      {:=, _, [{:artifact, _, _}, _]}, {env, l} -> {env, l}
      {:=, _, [{v, _, ctx}, rhs]}, {env, l} when is_atom(v) and is_atom(ctx) ->
        e = T.tr(rhs, env)
        {Map.put(env, v, {:path, {:var, v}, []}) |> Map.put({:def, v}, e) |> Map.update(:order, [v], &(&1 ++ [v])), l}
      other, {env, l} -> {env, other || l}
    end)
    last = List.last(stmts)
    {env, last}
  end
end
