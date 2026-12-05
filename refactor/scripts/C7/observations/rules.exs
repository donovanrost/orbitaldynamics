defmodule Rules do
  # Convert `or`-chains of observation tests over `summary` into data rules.
  def convert(fname, body, known) do
    parts = flatten_or(body)
    results = Enum.map(parts, &part(&1, known))
    if Enum.all?(results, &match?({:ok, _}, &1)), do: {:ok, Enum.map(results, fn {:ok, r} -> r end)}, else: {:error, Enum.filter(results, &match?({:error, _}, &1))}
  end
  defp flatten_or({:or, _, [a, b]}), do: flatten_or(a) ++ flatten_or(b)
  defp flatten_or(x), do: [x]
  defp spath({:summary, _, _}), do: {:ok, []}
  defp spath({:||, _, [{{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [inner, k]}, {:%{}, _, []}]}) when is_binary(k) do
    with {:ok, p} <- spath(inner), do: {:ok, p ++ [k]}
  end
  defp spath({{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [inner, k]}) when is_binary(k) do
    with {:ok, p} <- spath(inner), do: {:ok, p ++ [k]}
  end
  defp spath(_), do: :error
  defp part({:positive_integer_observation?, _, [s, k]}, _) when is_binary(k) do
    case spath(s) do {:ok, p} -> {:ok, %{"positive_int" => p ++ [k]}}; _ -> {:error, :pi} end
  end
  defp part({:>, _, [{:map_size, _, [x]}, 0]}, _) do
    case spath(x) do {:ok, p} -> {:ok, %{"nonempty" => p}}; _ -> {:error, :ms} end
  end
  defp part({:!=, _, [{:list_values, _, [s, k]}, []]}, _) when is_binary(k) do
    case spath(s) do {:ok, p} -> {:ok, %{"nonempty" => p ++ [k]}}; _ -> {:error, :lv} end
  end
  defp part({name, _, [{:summary, _, _}]}, known) when is_atom(name) do
    if Atom.to_string(name) in known, do: {:ok, %{"rule" => String.trim_trailing(Atom.to_string(name), "?")}}, else: {:error, {:call, name}}
  end
  defp part(other, _), do: {:error, Macro.to_string(other) |> String.slice(0, 160)}
end
