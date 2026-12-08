defmodule Orbital.Artifact.Spec.Mutations do
  @moduledoc """
  Single-field breakages of a valid artifact, generated from its spec, for checking that a
  spec validator rejects what it should.

  `mutations/2` yields one broken copy per constrained field: each required field dropped; a
  wrong-typed value per field; an out-of-vocabulary value per enum; a pattern or range
  violation per constrained field. Mutations recurse into nested objects and the first element
  of nested lists. `check/3` runs the validator over them and reports every survivor, a
  mutation for which the validator reported no error at or under the mutated path
  (`$.a` is covered by an error at `$.a`, `$.a[0]` or `$.a.b`):

      artifacts = Mutations.find_artifacts("study_results", &Mutations.matches?(&1, MySpec))
      result = Mutations.check(MySpec, artifacts)
      assert result.survivors == []

  ## Speed

  Mutations only touch list element `[0]`, so before mutating, `prune/2` keeps only the first
  element of every list of objects the spec declares (lists the spec pins to a constant are
  left whole). When the pruned artifact no longer validates
  (count cross-checks, for instance) the mutations are still applied to it, and a mutation must
  then add an error the pruned artifact did not already have (`base: :pruned_baseline`).
  Mutations are validated in parallel, and at most `:max_mutations` (an evenly spaced sample)
  are checked.

  ## Exceptions

  A deliberately lenient field is excepted per contract with `:allow`, a list of
  `{kind, path_regex}` matched against the survivor labels (`"type:$.a.b"`); an allowed
  survivor is returned under `:allowed` so the exception stays visible. The generator already
  derives what is breakable from the declared types: free-form fields (`:json_term`) get no
  mutation, and only required fields are dropped.
  """

  @type mutation :: %{
          kind: String.t(),
          path: String.t(),
          steps: [String.t() | non_neg_integer()],
          op: :delete | {:put, term()}
        }

  # --- artifacts -------------------------------------------------------------

  @doc "True when `map` looks like an instance of `spec_module` (by `schema_contract` or `artifact_type`)."
  def matches?(%{} = map, spec_module) do
    spec = spec_module.__spec__()

    map["schema_contract"] == spec.contract or
      (is_binary(spec.family) and map["artifact_type"] == spec.family)
  end

  def matches?(_other, _spec_module), do: false

  @doc """
  Decodes every `*.json` file under `dir` and returns each map for which `matcher` is
  true, including maps nested anywhere inside a file. Duplicates are removed.
  """
  @spec find_artifacts(Path.t(), (map() -> boolean())) :: [map()]
  def find_artifacts(dir, matcher) when is_function(matcher, 1) do
    dir
    |> Path.join("**/*.json")
    |> Path.wildcard()
    |> Enum.sort()
    |> Enum.flat_map(fn file -> file |> File.read!() |> JSON.decode!() |> collect(matcher) end)
    |> Enum.uniq()
  end

  @doc """
  Like `find_artifacts/2` for several matchers at once, decoding each file a single time:
  `matchers` maps a key to a matcher, the result maps each key to its artifacts.
  """
  @spec find_artifacts_by(Path.t(), %{optional(term()) => (map() -> boolean())}) :: %{
          optional(term()) => [map()]
        }
  def find_artifacts_by(dir, matchers) when is_map(matchers) do
    matcher = fn map -> for {key, match?} <- matchers, match?.(map), do: key end

    found =
      dir
      |> Path.join("**/*.json")
      |> Path.wildcard()
      |> Enum.sort()
      |> Enum.flat_map(fn file ->
        file |> File.read!() |> JSON.decode!() |> collect_keyed(matcher)
      end)

    Map.new(matchers, fn {key, _} ->
      {key, for({k, artifact} <- found, k == key, uniq: true, do: artifact)}
    end)
  end

  defp collect_keyed(%{} = map, matcher) do
    own = for key <- matcher.(map), do: {key, map}
    own ++ Enum.flat_map(Map.values(map), &collect_keyed(&1, matcher))
  end

  defp collect_keyed(list, matcher) when is_list(list),
    do: Enum.flat_map(list, &collect_keyed(&1, matcher))

  defp collect_keyed(_other, _matcher), do: []

  defp collect(%{} = map, matcher) do
    own = if matcher.(map), do: [map], else: []
    own ++ Enum.flat_map(Map.values(map), &collect(&1, matcher))
  end

  defp collect(list, matcher) when is_list(list), do: Enum.flat_map(list, &collect(&1, matcher))
  defp collect(_other, _matcher), do: []

  # --- pruning ---------------------------------------------------------------

  @doc """
  Keeps only the first element of every list of objects that `spec_module` declares, at any
  depth (through nested and contract fields), and leaves untouched what a constraint pins to
  a constant: pruning a list the spec compares with `const:` would only make it invalid.
  Lists of scalars, and values the spec leaves free-form, are pruned blindly (lists of objects
  to their first element) or kept.
  """
  @spec prune(module(), map()) :: map()
  def prune(spec_module, artifact), do: prune_fields(spec_module.__spec__(), artifact, nil)

  defp prune_fields(%{fields: fields} = spec, %{} = map, catalog) do
    catalog = Map.get(spec, :catalog) || catalog

    Enum.reduce(fields, map, fn field, acc ->
      case Map.fetch(acc, field.name) do
        {:ok, value} -> Map.put(acc, field.name, prune_value(field.type, value, catalog))
        :error -> acc
      end
    end)
  end

  defp prune_fields(_spec, other, _catalog), do: other

  defp prune_value(type, value, catalog) do
    if const?(type), do: value, else: prune_typed(type, value, catalog)
  end

  defp prune_typed({:object, fields, _}, %{} = value, catalog),
    do: prune_fields(%{fields: fields}, value, catalog)

  defp prune_typed({:nested, module, _}, %{} = value, catalog),
    do: prune_fields(module.__spec__(), value, catalog)

  defp prune_typed({:contract, name, _}, %{} = value, catalog) do
    case (catalog || Orbital.Artifact.Catalog).fetch(name) do
      {:ok, module, _contract} ->
        if function_exported?(module, :__spec__, 0),
          do: prune_fields(module.__spec__(), value, catalog),
          else: value

      _other ->
        value
    end
  end

  defp prune_typed({:list_of, {kind, _, _} = item, _}, [first | _], catalog)
       when kind in [:object, :nested, :contract],
       do: [prune_value(item, first, catalog)]

  defp prune_typed({:list_of, {:list_of, _, _} = item, _}, [first | _], catalog),
    do: [prune_value(item, first, catalog)]

  defp prune_typed({:list_of, _item, _}, value, _catalog), do: value
  defp prune_typed(_type, value, _catalog), do: prune_blind(value)

  defp prune_blind(%{} = map), do: Map.new(map, fn {key, value} -> {key, prune_blind(value)} end)
  defp prune_blind([first | _rest]) when is_map(first) or is_list(first), do: [prune_blind(first)]
  defp prune_blind(other), do: other

  # A constant replaces the type checks (any other value is "must equal <const>").
  defp const?(type) do
    opts = elem(type, tuple_size(type) - 1)
    is_list(opts) and Keyword.keyword?(opts) and Keyword.has_key?(opts, :const)
  end

  # --- checking --------------------------------------------------------------

  @max_mutations 1000

  @doc """
  Validates every mutation of a valid artifact under `spec_module` and returns
  `%{base:, total:, survivors:, allowed:}`.

  `artifact_or_artifacts` is one artifact or a list; from a list the valid artifact with the
  most mutations is used. `base` says what the mutations were applied to:

    * `:pruned`: the pruned artifact, which validates;
    * `:pruned_baseline`: the artifact validates but its pruned form does not (a count
      cross-check, for instance), so a mutation must add an error at or under its path that the
      pruned artifact did not already have;
    * `:none`: no artifact validates; nothing is mutated. Pass a valid one.

  Survivors are `%{label:, issues:}`. Options: `:allow`, a list of `{kind, path_regex}`, and
  `:max_mutations` (default 1000): a contract that generates more is checked on an evenly
  spaced sample (`generated` says how many there were, `total` how many were checked).
  """
  @spec check(module(), map() | [map()], keyword()) :: map()
  def check(spec_module, artifact_or_artifacts, opts \\ []) do
    allow = Keyword.get(opts, :allow, [])
    max = Keyword.get(opts, :max_mutations, @max_mutations)

    case prepare(spec_module, List.wrap(artifact_or_artifacts)) do
      nil ->
        %{base: :none, generated: 0, total: 0, survivors: [], allowed: []}

      {kind, base, baseline} ->
        generated = mutations(spec_module, base)
        mutations = sample(generated, max)

        survivors =
          mutations
          |> Task.async_stream(
            fn mutation ->
              mutated = apply_op(base, mutation.steps, mutation.op)
              issues = errors(spec_module, mutated) -- baseline

              if Enum.any?(issues, &covers?(&1["path"], mutation.path)),
                do: nil,
                else: %{
                  label: label(mutation),
                  issues: Enum.map(issues, &{&1["path"], &1["message"]})
                }
            end,
            max_concurrency: System.schedulers_online(),
            ordered: true,
            timeout: :infinity
          )
          |> Enum.flat_map(fn {:ok, survivor} -> List.wrap(survivor) end)

        {allowed, unexpected} =
          Enum.split_with(survivors, fn %{label: label} ->
            Enum.any?(allow, fn {kind, regex} ->
              String.starts_with?(label, kind <> ":") and Regex.match?(regex, label)
            end)
          end)

        %{
          base: kind,
          generated: length(generated),
          total: length(mutations),
          survivors: unexpected,
          allowed: allowed
        }
    end
  end

  # Evenly spaced sample of at most `n` items, in order.
  defp sample(list, n) when length(list) <= n, do: list

  defp sample(list, n) do
    step = length(list) / n
    for i <- 0..(n - 1), do: Enum.at(list, trunc(i * step))
  end

  # The base to mutate: the valid artifact with the most mutations, pruned.
  defp prepare(spec_module, artifacts) do
    artifacts
    |> Enum.flat_map(fn artifact ->
      pruned = prune(spec_module, artifact)

      case errors(spec_module, pruned) do
        [] ->
          [{:pruned, pruned, []}]

        baseline ->
          if errors(spec_module, artifact) == [],
            do: [{:pruned_baseline, pruned, baseline}],
            else: []
      end
    end)
    |> Enum.max_by(
      fn {_kind, pruned, _baseline} -> length(mutations(spec_module, pruned)) end,
      fn -> nil end
    )
  end

  defp errors(spec_module, artifact) do
    for %{"severity" => "error"} = issue <- spec_module.issues(artifact, "$"), do: issue
  rescue
    error ->
      [
        %{
          "severity" => "error",
          "path" => "$",
          "message" => "validator crashed: " <> Exception.message(error)
        }
      ]
  end

  defp label(%{kind: kind, path: path}), do: "#{kind}:#{path}"

  defp covers?(path, mutated),
    do: path == mutated or String.starts_with?(path, [mutated <> ".", mutated <> "["])

  # --- generation ------------------------------------------------------------

  @doc """
  The single-field mutations of `artifact` under `spec_module`, each
  `%{kind:, path:, steps:, op:}`. Kinds: `drop`, `type`, `enum`, `pattern`, `range`.
  """
  @spec mutations(module(), map()) :: [mutation()]
  def mutations(spec_module, artifact) do
    for {kind, path, steps, op} <- mutate_fields(spec_module.__spec__().fields, artifact, [], "$") do
      %{kind: kind, path: path, steps: steps, op: op}
    end
  end

  defp mutate_fields(fields, map, steps, path) when is_map(map) do
    Enum.flat_map(fields, fn field ->
      here = steps ++ [field.name]
      field_path = "#{path}.#{field.name}"
      value = Map.get(map, field.name)
      present? = Map.has_key?(map, field.name)

      drop =
        if field.required in [true, :standalone] and present?,
          do: [{"drop", field_path, here, :delete}],
          else: []

      type_mutations =
        for {tag, bad} <- bad_values(field.type),
            do: {String.replace(tag, ~r/\d+$/, ""), field_path, here, {:put, bad}}

      # A constant field has no structure below it to break: any change is "must equal".
      below = if const?(field.type), do: [], else: descend(field.type, value, here, field_path)

      type_mutations ++ drop ++ below
    end)
  end

  defp mutate_fields(_fields, _value, _steps, _path), do: []

  defp descend({:object, fields, _}, %{} = value, steps, path),
    do: mutate_fields(fields, value, steps, path)

  defp descend({:nested, module, _}, %{} = value, steps, path),
    do: mutate_fields(module.__spec__().fields, value, steps, path)

  defp descend({:list_of, item, _}, [first | _], steps, path),
    do: descend(item, first, steps ++ [0], path <> "[0]")

  defp descend(_type, _value, _steps, _path), do: []

  defp bad_values({:string, _}), do: [{"type", 123}]
  defp bad_values({:stable_id, _}), do: [{"type", 123}, {"pattern", "not a stable id"}]
  defp bad_values({:integer, opts}), do: [{"type", "not_an_integer"}] ++ range_values(opts)
  defp bad_values({:number, opts}), do: [{"type", "not_a_number"}] ++ range_values(opts)
  defp bad_values({:boolean, _}), do: [{"type", "not_a_boolean"}]
  defp bad_values({:map, _}), do: [{"type", []}]
  defp bad_values({:list, _}), do: [{"type", "not_a_list"}]
  defp bad_values({:enum, _, _}), do: [{"type", 123}, {"enum", "__out_of_enum__"}]
  defp bad_values({:vector, _, _}), do: [{"type", "not_a_vector"}, {"type2", [1]}]
  defp bad_values({:list_of, item, _}), do: [{"type", "not_a_list"}] ++ item_values(item)
  defp bad_values({:map_of, _, _}), do: [{"type", []}]
  defp bad_values({kind, _, _}) when kind in [:object, :nested, :contract], do: [{"type", []}]
  defp bad_values({:one_of, _, _}), do: [{"type", []}]
  defp bad_values({:json_term, _}), do: []
  defp bad_values({:null, _}), do: [{"type", "not_null"}]

  defp item_values({:enum, _, _}), do: [{"enum", ["__out_of_enum__"]}]
  defp item_values({:stable_id, _}), do: [{"pattern", ["not a stable id"]}]
  defp item_values({:string, _}), do: [{"type2", [123]}]
  defp item_values({:number, _}), do: [{"type2", ["not_a_number"]}]
  defp item_values(_item), do: []

  defp range_values(opts) do
    low = if opts[:min], do: [{"range", opts[:min] - 1}], else: []
    high = if opts[:max], do: [{"range2", opts[:max] + 1}], else: []
    low ++ high
  end

  @doc "Applies a mutation's `steps` and `op` to `artifact`."
  def apply_op(artifact, steps, op), do: update_at(artifact, steps, op)

  defp update_at(map, [key], :delete) when is_map(map), do: Map.delete(map, key)
  defp update_at(map, [key], {:put, value}) when is_map(map), do: Map.put(map, key, value)

  defp update_at(map, [key | rest], op) when is_map(map),
    do: Map.update!(map, key, &update_at(&1, rest, op))

  defp update_at(list, [index | rest], op) when is_list(list) and is_integer(index),
    do: List.update_at(list, index, &update_at(&1, rest, op))
end
