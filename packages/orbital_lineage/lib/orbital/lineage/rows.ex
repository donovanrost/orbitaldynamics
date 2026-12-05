defmodule Orbital.Lineage.Rows do
  @moduledoc """
  The row stages (`review_rows` and `handoff_rows`): a row built from a source row is mostly the
  same fields copied over, plus a few computed ones. A row spec declares both:

      %{
        computed: [{target, expression}],
        passthrough: [key],          # target and source key are the same
        via: [{reader, [key]}],      # target and source key are the same, read as `reader.(row, key)`
        merge: [map_expression],     # optional, merged over the built row (later entries win)
        compact: &Encoding.compact_map/1   # optional, applied to the built row
      }

  `build/3` evaluates every expression against the source row and the `env` (`%{rank: 3,
  functions: %{name => fun}, ...}`) and returns the row; with the default `compact`, `nil`
  fields are dropped.

  Expressions:

    * `"key"` or `{:key, key}` - the source row's value;
    * `{:first, [expression]}` - the first truthy value (`a || b || c`);
    * `{:default, key, value}` - `Map.get(row, key, value)`;
    * `{:path, [key]}` - `get_in(row, path)`;
    * `{:const, value}`; `{:env, name}`; `:row` (the source row itself);
    * `{:call, name, [expression]}` - `env.functions[name]` applied to the arguments;
    * `{:fun, fun}` / `{:env_fun, fun}` - `fun.(row)` / `fun.(row, env)`;
    * `{:bound, name}` / `{:from, name, key}` - a value the caller bound in `env.bound`
      (for example the matched policy rule of the row), and one of its keys;
    * `{:from_path, name, path}` - a nested value of a bound map;
    * `{:map, fun, expression}` - `fun` applied to the value;
    * `{:first_where, fun, expressions}` - the first value `fun` accepts (`Enum.find/2`);
    * `{:non_empty, expression}` - the value when it is a map with entries, else `nil`;
    * `{:text, parts}` - strings and expressions concatenated (`to_string/1`).

  `merge` entries are map expressions: `{:take, keys}` (`Map.take(row, keys)`, so a `nil` the
  source row holds overrides a computed value), `{:merge_fun, fun}` / `{:merge_env_fun, fun}`
  (`fun.(row)` / `fun.(row, env)` returning a map) and `{:merge_call, name, [expression]}`
  (`env.functions[name]` applied to the arguments); `{:update, fun}` replaces the built row by
  `fun.(built, row, env)` (a merge that depends on what the row already holds). They run in order after `computed` and `passthrough`
  and before `compact`.
  """

  alias Orbital.Artifact.Encoding

  @type expression :: term()
  @type spec :: %{
          optional(:computed) => [{String.t(), expression()}],
          optional(:passthrough) => [String.t()],
          optional(:via) => [{(map(), String.t() -> term()), [String.t()]}],
          optional(:merge) => [term()],
          optional(:compact) => (map() -> map())
        }

  @doc "Builds the row of `spec` from the source `row` (see the module documentation)."
  @spec build(spec(), map(), map()) :: map()
  def build(spec, row, env \\ %{}) do
    computed =
      Enum.map(Map.get(spec, :computed, []), fn {target, expr} ->
        {target, value(expr, row, env)}
      end)

    passthrough = Enum.map(Map.get(spec, :passthrough, []), &{&1, Map.get(row, &1)})

    via =
      for {reader, keys} <- Map.get(spec, :via, []), key <- keys, do: {key, reader.(row, key)}

    merged =
      Enum.reduce(Map.get(spec, :merge, []), Map.new(computed ++ passthrough ++ via), fn
        {:update, fun}, acc -> fun.(acc, row, env)
        expr, acc -> Map.merge(acc, merge_value(expr, row, env))
      end)

    compact = Map.get(spec, :compact, &Encoding.compact_map/1)
    compact.(merged)
  end

  defp merge_value({:take, keys}, row, _env), do: Map.take(row, keys)
  defp merge_value({:merge_fun, fun}, row, _env), do: fun.(row)
  defp merge_value({:merge_env_fun, fun}, row, env), do: fun.(row, env)

  defp merge_value({:merge_call, name, arguments}, row, env) do
    apply(Map.fetch!(env.functions, name), Enum.map(arguments, &value(&1, row, env)))
  end

  @doc """
  Puts the value of every `{key, expression}` of `fills` into `target` where `target` has no
  value yet (`nil`, `""`, `[]` and `%{}` count as no value); values that are themselves empty
  are not put. `env` is the evaluation environment of the expressions.
  """
  @spec fill_absent(map(), map(), [{String.t(), expression()}], map()) :: map()
  def fill_absent(target, row, fills, env \\ %{}) do
    Enum.reduce(fills, target, fn {key, expression}, acc ->
      value = value(expression, row, env)

      cond do
        value in [nil, "", [], %{}] -> acc
        Map.get(acc, key) in [nil, "", [], %{}] -> Map.put(acc, key, value)
        true -> acc
      end
    end)
  end

  @doc "Evaluates one expression."
  @spec value(expression(), map(), map()) :: term()
  def value(key, row, _env) when is_binary(key), do: Map.get(row, key)
  def value({:key, key}, row, _env), do: Map.get(row, key)
  def value({:default, key, default}, row, _env), do: Map.get(row, key, default)
  def value({:path, path}, row, _env), do: get_in(row, path)
  def value({:const, value}, _row, _env), do: value
  def value({:env, name}, _row, env), do: Map.get(env, name)
  def value(:row, row, _env), do: row
  def value({:fun, fun}, row, _env), do: fun.(row)

  def value({:env_fun, fun}, row, env), do: fun.(row, env)
  def value({:bound, name}, _row, env), do: env |> Map.get(:bound, %{}) |> Map.get(name)

  def value({:from, name, key}, _row, env),
    do: env |> Map.get(:bound, %{}) |> Map.get(name) |> Map.get(key)

  def value({:non_empty, expression}, row, env) do
    case value(expression, row, env) do
      %{} = map when map_size(map) > 0 -> map
      _other -> nil
    end
  end

  def value({:from_path, name, path}, _row, env),
    do: env |> Map.get(:bound, %{}) |> Map.get(name) |> get_in(path)

  def value({:map, fun, expression}, row, env), do: fun.(value(expression, row, env))

  def value({:first_where, fun, expressions}, row, env),
    do: expressions |> Enum.map(&value(&1, row, env)) |> Enum.find(fun)

  def value({:first, expressions}, row, env),
    do: Enum.find_value(expressions, &value(&1, row, env))

  def value({:call, name, arguments}, row, env) do
    apply(Map.fetch!(env.functions, name), Enum.map(arguments, &value(&1, row, env)))
  end

  def value({:text, parts}, row, env) do
    Enum.map_join(parts, fn
      part when is_binary(part) -> part
      expression -> expression |> value(row, env) |> to_string()
    end)
  end
end
