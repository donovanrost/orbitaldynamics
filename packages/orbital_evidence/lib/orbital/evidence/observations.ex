defmodule Orbital.Evidence.Observations do
  @moduledoc """
  Generic observation extractor for artifact contracts.

  Reference fixtures compare curated expected values with flat *observations* of an artifact:
  counts, selected fields, row-derived aggregates. Which observations a contract has is data,
  one `priv/observations/<contract>.json` declaration per contract, evaluated here:

      {
        "contract": "timeline_diff_report.v2",
        "vars": [{"name": "rows", "expr": {"map_rows": ["$.rows"]}}],
        "observations": {
          "schema_contract": "schema_contract",
          "row_count": {"length": ["$rows"]},
          "execution_boundary": "assumptions.execution_boundary"
        }
      }

  Expressions:

    * `"a.b"` as an observation value reads the dotted path from the artifact root;
    * `"$.a.b"` (root) and `"$name.a.b"` (a declared variable) are path references inside
      expressions; any other string, number, boolean or `null` is a literal;
    * `{"op": [args]}` calls operation `op` of `Orbital.Evidence.Observations.Ops` with the
      evaluated arguments; `{"lit": value}` is a literal that is not a string or scalar list.

  `vars` are evaluated in order and may use earlier variables. With `"compact": true` the
  observations whose value is `nil`, `%{}` or `[]` are dropped.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Evidence.Observations.Ops

  @doc """
  Contracts that have an observation declaration.
  """
  @spec contracts() :: [String.t()]
  def contracts do
    declarations() |> Map.keys() |> Enum.sort()
  end

  @doc """
  Builds the flat observations of `artifact` under `contract`.

  Raises `ArgumentError` for a contract without a declaration.
  """
  @spec build(String.t(), map()) :: map()
  def build(contract, %{} = artifact) when is_binary(contract) do
    case Map.fetch(declarations(), contract) do
      {:ok, declaration} ->
        evaluate(declaration, Encoding.stringify_keys(artifact, keys_only: true))

      :error ->
        unsupported(contract)
    end
  end

  def build(contract, _artifact), do: unsupported(contract)

  defp unsupported(contract),
    do: raise(ArgumentError, "unsupported artifact observation contract: #{inspect(contract)}")

  defp evaluate(declaration, artifact) do
    vars =
      declaration
      |> Map.get("vars", [])
      |> Enum.reduce(%{}, fn %{"name" => name, "expr" => expr}, vars ->
        Map.put(vars, name, value(expr, %{root: artifact, vars: vars}))
      end)

    context = %{root: artifact, vars: vars}

    observations =
      Map.new(declaration["observations"], fn {key, expr} -> {key, top(expr, context)} end)

    if declaration["compact"] do
      observations |> Enum.reject(fn {_key, value} -> value in [nil, %{}, []] end) |> Map.new()
    else
      observations
    end
  end

  # An observation value that is a plain string is a path from the artifact root.
  defp top("$" <> _ = expr, context), do: value(expr, context)
  defp top(path, context) when is_binary(path), do: follow(context.root, String.split(path, "."))
  defp top(expr, context), do: value(expr, context)

  defp value("$.", context), do: context.root
  defp value("$." <> path, context), do: follow(context.root, String.split(path, "."))
  defp value("$", _context), do: nil

  defp value("$" <> path, context) do
    [name | segments] = String.split(path, ".")
    follow(Map.get(context.vars, name), segments)
  end

  defp value(%{"lit" => literal}, _context), do: literal

  defp value(%{} = call, context) when map_size(call) == 1 do
    [{name, args}] = Map.to_list(call)
    Ops.call(name, Enum.map(args, &value(&1, context)))
  end

  defp value(literal, _context), do: literal

  defp follow(value, []), do: value
  defp follow(%{} = map, [segment | rest]), do: follow(Map.get(map, segment), rest)
  defp follow(_other, _segments), do: nil

  defp declarations do
    case :persistent_term.get({__MODULE__, :declarations}, nil) do
      nil ->
        loaded = load_declarations()
        :persistent_term.put({__MODULE__, :declarations}, loaded)
        loaded

      loaded ->
        loaded
    end
  end

  defp load_declarations do
    :orbital_evidence
    |> Application.app_dir("priv/observations")
    |> Path.join("*.v*.json")
    |> Path.wildcard()
    |> Map.new(fn file ->
      declaration = file |> File.read!() |> JSON.decode!()
      {declaration["contract"], declaration}
    end)
  end
end
