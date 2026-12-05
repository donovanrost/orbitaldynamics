defmodule Orbital.Evidence.Observations.Ops do
  @moduledoc """
  The operation vocabulary of `Orbital.Evidence.Observations`.

  Observation declarations (`priv/observations/*.json`) are data; each `{"name": [args]}`
  expression calls one operation here with already-evaluated arguments. `call/2` dispatches by
  name: first the small set of general operations (`"get"`, `"or"`, `"join"`, row filters,
  counting, ...), then the registered row/summary helpers (grouping, counting and
  summarising rows) carried over from the per-contract extractors.

  Row predicates are data too: a map such as `%{"eq" => ["status", "passed"]}` evaluated by
  `test/2`.
  """

  @rules_path Path.expand("../../../../priv/observations/_pressure_rules.json", __DIR__)
  @external_resource @rules_path
  @pressure_rules @rules_path |> File.read!() |> JSON.decode!()

  @helpers __HELPERS__
           |> Map.new(fn {name, arity} -> {Atom.to_string(name), {name, arity}} end)

  @doc "Evaluates operation `name` on evaluated `args`."
  @spec call(String.t(), [term()]) :: term()
  def call(name, args) when is_binary(name) and is_list(args) do
    case builtin(name, args) do
      {:ok, value} -> value
      :error -> helper(name, args)
    end
  end

  defp helper(name, args) do
    case Map.fetch(@helpers, name) do
      {:ok, {fun, arity}} when length(args) == arity -> apply(__MODULE__, fun, args)
      _other -> raise ArgumentError, "unsupported observation operation: #{inspect(name)}/#{length(args)}"
    end
  end

  # -- general operations ------------------------------------------------------------------

  defp builtin("get", [map, key]), do: {:ok, get(map, key)}
  defp builtin("get_default", [map, key, default]) when is_map(map), do: {:ok, Map.get(map, key, default)}
  defp builtin("get_default", [_map, _key, default]), do: {:ok, default}
  defp builtin("or", [a, b]), do: {:ok, a || b}
  defp builtin("bor", [a, b]), do: {:ok, a || b}
  defp builtin("band", [a, b]), do: {:ok, a && b}
  defp builtin("not", [a]), do: {:ok, not a}
  defp builtin("member", [value, list]) when is_list(list), do: {:ok, value in list}
  defp builtin("length", [list]) when is_list(list), do: {:ok, length(list)}
  defp builtin("length", [_other]), do: {:ok, 0}
  defp builtin("if", [condition, then_value, else_value]), do: {:ok, if(condition, do: then_value, else: else_value)}
  defp builtin("gt", [a, b]), do: {:ok, a > b}
  defp builtin("gte", [a, b]), do: {:ok, a >= b}
  defp builtin("lt", [a, b]), do: {:ok, a < b}
  defp builtin("eq", [a, b]), do: {:ok, a == b}
  defp builtin("neq", [a, b]), do: {:ok, a != b}
  defp builtin("add", [a, b]), do: {:ok, a + b}
  defp builtin("sub", [a, b]), do: {:ok, a - b}
  defp builtin("map_size", [map]) when is_map(map), do: {:ok, map_size(map)}
  defp builtin("join", [list, separator]), do: {:ok, Enum.join(list, separator)}
  defp builtin("sort", [list]), do: {:ok, Enum.sort(list)}
  defp builtin("uniq", [list]), do: {:ok, Enum.uniq(list)}
  defp builtin("sum", [list]), do: {:ok, Enum.sum(list)}
  defp builtin("at", [list, index]), do: {:ok, Enum.at(list, index)}
  defp builtin("first", [list]), do: {:ok, List.first(list)}
  defp builtin("first", [list, default]), do: {:ok, List.first(list, default)}
  defp builtin("last", [list]), do: {:ok, List.last(list)}
  defp builtin("last", [list, default]), do: {:ok, List.last(list, default)}
  defp builtin("wrap", [value]), do: {:ok, List.wrap(value)}
  defp builtin("list", items), do: {:ok, items}
  defp builtin("keys", [map]) when is_map(map), do: {:ok, Map.keys(map)}
  defp builtin("values", [map]) when is_map(map), do: {:ok, Map.values(map)}
  defp builtin("drop", [map, keys]), do: {:ok, Map.drop(map, keys)}
  defp builtin("frequencies", [list]), do: {:ok, Enum.frequencies(list)}
  defp builtin("reject_nil", [list]), do: {:ok, Enum.reject(list, &is_nil/1)}
  defp builtin("only_binaries", [list]), do: {:ok, Enum.filter(list, &is_binary/1)}
  defp builtin("only_numbers", [list]), do: {:ok, Enum.filter(list, &is_number/1)}
  defp builtin("pluck", [rows, key]), do: {:ok, Enum.map(rows, &Map.get(&1, key))}
  defp builtin("pluck_count", [rows, key]), do: {:ok, Enum.map(rows, &count(&1, key))}
  defp builtin("pluck_eq", [rows, key, value]), do: {:ok, Enum.map(rows, &(Map.get(&1, key) == value))}
  defp builtin("pluck_path", [rows, path]), do: {:ok, Enum.map(rows, &get_in(&1, path))}
  defp builtin("pluck_first_of", [rows, keys]), do: {:ok, Enum.map(rows, fn row -> Enum.find_value(keys, &Map.get(row, &1)) end)}
  defp builtin("flat_list_values", [rows, key]), do: {:ok, Enum.flat_map(rows, &list_values(&1, key))}
  defp builtin("flat_wrap", [rows, key]), do: {:ok, Enum.flat_map(rows, &List.wrap(Map.get(&1, key)))}
  defp builtin("flat_map_rows", [rows, key]), do: {:ok, Enum.flat_map(rows, &map_rows(&1, key))}
  defp builtin("max_number", [rows, key]), do: {:ok, rows |> Enum.map(&Map.get(&1, key)) |> Enum.filter(&is_number/1) |> Enum.max(fn -> 0 end)}
  defp builtin("string_length", [value]) when is_binary(value), do: {:ok, String.length(value)}
  defp builtin("string_length", [_value]), do: {:ok, 0}
  defp builtin("field_of", [value, key]) when is_map(value), do: {:ok, Map.get(value, key)}
  defp builtin("field_of", [_value, _key]), do: {:ok, nil}
  defp builtin("pred_count", [rows, spec]), do: {:ok, Enum.count(rows, &test(spec, &1))}
  defp builtin("pred_filter", [rows, spec]), do: {:ok, Enum.filter(rows, &test(spec, &1))}
  defp builtin("pred_reject", [rows, spec]), do: {:ok, Enum.reject(rows, &test(spec, &1))}
  defp builtin("pred_find", [rows, spec]), do: {:ok, Enum.find(rows, &test(spec, &1))}
  defp builtin("fn", [spec]), do: {:ok, &test(spec, &1)}
  defp builtin("named_count", [rows, name]), do: {:ok, Enum.count(rows, &named(name, &1))}
  defp builtin("named_filter", [rows, name]), do: {:ok, Enum.filter(rows, &named(name, &1))}
  defp builtin("named_reject", [rows, name]), do: {:ok, Enum.reject(rows, &named(name, &1))}
  defp builtin("named_find", [rows, name]), do: {:ok, Enum.find(rows, &named(name, &1))}
  defp builtin("pressure", [summary, rule]), do: {:ok, pressure?(summary, rule)}

  defp builtin("embedded_observations", [contract, %{} = artifact]),
    do: {:ok, Orbital.Evidence.Observations.build(contract, artifact)}

  defp builtin("embedded_observations", [_contract, _artifact]), do: {:ok, %{}}
  defp builtin(_name, _args), do: :error

  defp get(map, key) when is_map(map), do: Map.get(map, key)
  defp get(_other, _key), do: nil

  defp named(name, row) do
    case Map.fetch(@helpers, name) do
      {:ok, {fun, 1}} -> apply(__MODULE__, fun, [row])
      _other -> raise ArgumentError, "unsupported named row predicate: #{inspect(name)}"
    end
  end

  # -- row predicates ----------------------------------------------------------------------

  @doc """
  Tests a row against a predicate spec.

  Specs: `{"eq": [key, value]}`, `{"ne": [key, value]}`, `{"gt": [key, number, default]}`,
  `{"positive": key}` (a number above zero), `{"has_key": key}`, `{"list_has": [key, value]}`,
  `{"or": [spec, spec]}`, `{"and": [spec, spec]}` and `{"always": true}`.
  """
  @spec test(map(), map()) :: boolean()
  def test(%{"eq" => [key, value]}, row), do: Map.get(row, key) == value
  def test(%{"ne" => [key, value]}, row), do: Map.get(row, key) != value
  def test(%{"gt" => [key, number, default]}, row), do: Map.get(row, key, default) > number
  def test(%{"positive" => key}, row), do: positive_number?(Map.get(row, key))
  def test(%{"has_key" => key}, row), do: Map.has_key?(row, key)
  def test(%{"list_has" => [key, value]}, row), do: is_list(row[key]) and value in row[key]
  def test(%{"or" => [a, b]}, row), do: test(a, row) or test(b, row)
  def test(%{"and" => [a, b]}, row), do: test(a, row) and test(b, row)
  def test(%{"always" => true}, _row), do: true

  # -- pressure rules ----------------------------------------------------------------------

  # A summary map shows "pressure" when any listed condition holds; rules live in
  # priv/observations/_pressure_rules.json.
  defp pressure?(summary, rule) do
    @pressure_rules |> Map.fetch!(rule) |> Enum.any?(&pressure_item?(summary, &1))
  end

  defp pressure_item?(summary, %{"positive_int" => path}) do
    {key, parent} = List.pop_at(path, -1)
    positive_integer_observation?(path_value(summary, parent) || %{}, key)
  end

  defp pressure_item?(summary, %{"nonempty" => path}) do
    case path_value(summary, path) do
      %{} = map -> map_size(map) > 0
      list when is_list(list) -> list != []
      _other -> false
    end
  end

  defp pressure_item?(summary, %{"rule" => rule}), do: pressure?(summary, rule)

  defp path_value(value, []), do: value
  defp path_value(%{} = map, [key | rest]), do: path_value(Map.get(map, key), rest)
  defp path_value(_other, _path), do: nil

  # -- row and summary helpers -------------------------------------------------------------

