defmodule Orbital.Artifact.Spec.Validator do
  @moduledoc """
  Validator derived from an `Orbital.Artifact.Spec` declaration.

  Issues are `%{"severity" => "error", "path" => path, "message" => message}` maps, the
  same shape and (for the shared checks) the same messages as the hand-written
  validators in `PrimitiveValidation`. Paths are `$.field`, `$.field[2]`, `$.field.key`.

  Issues come out in declaration order; hand-written validators prepended and so
  produced the reverse. Compare issue lists as sets.

  Rules:
    * a field declared `required: :standalone` is required only when the spec is validated
      as the contract itself, not when embedded through `nested/1`;
    * a required field must be present (`is required`);
    * an optional field may be absent, `nil` or `:null`; a required field may be
      `nil`/`:null` only when declared `nullable: true`;
    * every present value is checked against its type and constraints;
    * `semantic_checks/2` (when the module defines it) runs only if the primitive
      checks found nothing, so it may assume the declared types. Issues that come from a
      `nested/1` or `contract/1` field (below the field itself) are tagged internally as
      `:nested`; fields declared with `check:` run their check after `semantic_checks/2`; a spec declared with `semantic_checks: :after_own_primitives` still runs its
      `semantic_checks/2` when only nested issues exist (the checks must then tolerate
      invalid nested values). The tag never leaves `issues/3`.
  """

  alias Orbital.Artifact.{CollectionValidation, StableIdValidation}
  alias Orbital.Artifact.Spec
  alias Orbital.Artifact.Spec.Types

  @nested_tag "__nested__"
  @cache_key {__MODULE__, :cache}

  @doc "Validation issues for `artifact` under `spec`, rooted at `path`."
  @spec issues(Spec.t(), term(), String.t()) :: [map()]
  def issues(spec, artifact, path \\ "$")

  def issues(%Spec{json_boundary: true} = spec, artifact, path) when is_binary(path) do
    case Orbital.Artifact.JsonSafety.errors(artifact, path) do
      [] -> issues(%{spec | json_boundary: false}, artifact, path)
      safety_issues -> safety_issues
    end
  end

  def issues(%Spec{} = spec, artifact, path) when is_binary(path) do
    with_cache(fn ->
      spec |> root_issues(artifact, path, :field, :root) |> Enum.map(&Map.delete(&1, @nested_tag))
    end)
  end

  # Vocabulary sources (lazy `{module, function, args}` calls that may build large capability
  # maps), constants and compiled regexes are resolved once per validation, not once per value.
  # The cache lives in the process dictionary for the duration of the outermost call only, so
  # it never goes stale across calls (registries and code may change between validations);
  # nested validations (`contract/1` fields re-enter through `issues/3`) share it.
  defp with_cache(fun) do
    case Process.get(@cache_key) do
      nil ->
        Process.put(@cache_key, %{})

        try do
          fun.()
        after
          Process.delete(@cache_key)
        end

      _cache ->
        fun.()
    end
  end

  defp cached(key, compute) do
    case Process.get(@cache_key) do
      nil ->
        compute.()

      cache ->
        case cache do
          %{^key => value} ->
            value

          _ ->
            value = compute.()
            Process.put(@cache_key, Map.put(cache, key, value))
            value
        end
    end
  end

  defp vocabulary(source) when is_list(source),
    do: cached({:vocabulary, source}, fn -> Types.resolve_vocabulary(source) end)

  defp vocabulary(source),
    do: cached({:vocabulary, source}, fn -> Types.resolve_vocabulary(source) end)

  defp regex(pattern),
    do: cached({:regex, pattern}, fn -> Regex.compile!(pattern, [:dollar_endonly]) end)

  defp resolve_const({:source, _} = const),
    do: cached({:const, const}, fn -> Types.resolve_const(const) end)

  defp resolve_const({:source, _, _} = const),
    do: cached({:const, const}, fn -> Types.resolve_const(const) end)

  defp resolve_const(value), do: value

  defp root_issues(spec, artifact, path, context, mode) do
    issues = object_issues(spec, artifact, path, context, mode)

    # An issue the semantic checks repeat (same path and message) is reported once: with
    # `:after_own_primitives` they run beside failing nested values they also inspect.
    if run_semantic?(spec, issues),
      do: Enum.uniq_by(issues ++ semantic(spec, artifact, path), &Map.delete(&1, @nested_tag)),
      else: issues
  end

  defp run_semantic?(_spec, []), do: true
  defp run_semantic?(%Spec{semantic: :after_primitives}, _issues), do: false

  defp run_semantic?(%Spec{semantic: :after_own_primitives}, issues),
    do: Enum.all?(issues, &Map.has_key?(&1, @nested_tag))

  # Marks issues found inside a nested/contract value (not the "must be a map" on the field).
  defp tag_nested(issues), do: Enum.map(issues, &Map.put(&1, @nested_tag, true))

  defp semantic(%Spec{module: module, fields: fields, checked_fields: checked}, artifact, path) do
    own =
      if function_exported?(module, :semantic_checks, 2),
        do: module.semantic_checks(artifact, path),
        else: []

    own ++ field_checks((module && checked) || fields, artifact, path)
  end

  # Per-field semantic checks (`check: {module, function, args}`): the function receives the
  # issue accumulator, the field path, the value (`nil` when absent) and the declared args.
  defp field_checks(fields, artifact, path) when is_map(artifact) do
    for %{check: {module, function, args}, name: name} <- fields,
        issue <- apply(module, function, [[], "#{path}.#{name}", Map.get(artifact, name) | args]),
        do: issue
  end

  defp field_checks(_fields, _artifact, _path), do: []

  # A struct is a carrier, not a JSON object: report it once at its own path instead of listing
  # its `__struct__` and fields as undeclared keys.
  defp object_issues(_spec, value, path, context, _mode)
       when not is_map(value) or is_struct(value),
       do: [Spec.issue(path, not_object_message(context))]

  # Compiled declarations index sparse objects by their supplied keys. Only
  # failing fields need sorting to preserve declaration-order diagnostics.
  # A caller may project a declaration onto a nested object by clearing
  # its module and replacing its fields. Such inline specs have no index.
  defp object_issues(%Spec{module: module, field_index: index} = spec, map, path, _, mode)
       when not is_nil(module) and is_map(index) do
    {invalid, unknown} =
      :maps.fold(
        fn key, value, {invalid, unknown} = acc ->
          case index do
            %{^key => {position, field}} ->
              case present_issues(field, value, path, spec.catalog, mode) do
                [] -> acc
                errors -> {[{position, errors} | invalid], unknown}
              end

            _ when spec.closed ->
              {invalid, [key | unknown]}

            _ ->
              acc
          end
        end,
        {[], []},
        map
      )

    invalid =
      Enum.reduce(spec.required_fields, invalid, fn field, acc ->
        if required?(field, mode) and not Map.has_key?(map, field.name) do
          {position, _} = Map.fetch!(index, field.name)
          [{position, [Spec.issue("#{path}.#{field.name}", "is required")]} | acc]
        else
          acc
        end
      end)

    Enum.flat_map(Enum.sort(invalid), &elem(&1, 1)) ++
      Enum.map(Enum.sort(unknown), &Spec.issue("#{path}.#{&1}", "is not a declared field"))
  end

  defp object_issues(%Spec{} = spec, map, path, _context, mode) do
    field_issues(spec.fields, map, path, spec.catalog, mode) ++ closed_issues(spec, map, path)
  end

  defp not_object_message(:row), do: "must be an object"
  defp not_object_message(:field), do: "must be a map"

  defp closed_issues(%Spec{closed: false}, _map, _path), do: []

  defp closed_issues(%Spec{fields: fields}, map, path) do
    declared = MapSet.new(fields, & &1.name)

    map
    |> Map.keys()
    |> Enum.reject(&(is_binary(&1) and MapSet.member?(declared, &1)))
    |> Enum.sort()
    |> Enum.map(&Spec.issue("#{path}.#{&1}", "is not a declared field"))
  end

  # The field path is built only when it is needed (an issue, or a value that has to be
  # descended into); a valid scalar costs no string allocation.
  defp field_issues(fields, map, path, catalog, mode) do
    Enum.flat_map(fields, fn field ->
      case Map.fetch(map, field.name) do
        :error ->
          if required?(field, mode),
            do: [Spec.issue("#{path}.#{field.name}", "is required")],
            else: []

        {:ok, value} ->
          present_issues(field, value, path, catalog, mode)
      end
    end)
  end

  defp present_issues(field, value, path, catalog, mode) do
    cond do
      value in [nil, :null] and (field.nullable or not required?(field, mode)) -> []
      quick_valid?(field.type, value) -> []
      true -> value_issues_cached(field.type, value, "#{path}.#{field.name}", :field, catalog)
    end
  end

  # Path-free acceptance for the common scalar cases (a plain, unconstrained or simply
  # constrained type and a conforming value). `false` only means "not proven valid here":
  # the full check then runs and produces the issue.
  defp quick_valid?({:string, opts}, value),
    do: simple?(opts) and is_binary(value) and String.valid?(value)

  defp quick_valid?({:stable_id, opts}, value),
    do: simple?(opts) and is_binary(value) and StableIdValidation.valid?(value)

  defp quick_valid?({:integer, opts}, value), do: simple?(opts) and is_integer(value)
  defp quick_valid?({:number, opts}, value), do: simple?(opts) and is_number(value)
  defp quick_valid?({:boolean, opts}, value), do: simple?(opts) and is_boolean(value)
  defp quick_valid?({:json_term, opts}, _value), do: simple?(opts)

  defp quick_valid?({:enum, source, opts}, value),
    do: simple?(opts) and is_binary(value) and is_list(source) and value in source

  defp quick_valid?(_type, _value), do: false

  # No constraint that needs the full check (const, pattern, bounds, message override).
  defp simple?([]), do: true

  defp simple?(opts),
    do:
      not (Keyword.has_key?(opts, :const) or Keyword.has_key?(opts, :pattern) or
             Keyword.has_key?(opts, :min) or Keyword.has_key?(opts, :max))

  # `required: :standalone` fields are required only when the spec is validated as the
  # contract itself, not when it is embedded in a parent artifact.
  defp required?(%{required: :standalone}, mode), do: mode == :root
  defp required?(%{required: required}, _mode), do: required

  @doc "Issues for `value` against `type` at `path`."
  def value_issues(type, value, path, context \\ :field, catalog \\ nil) do
    with_cache(fn -> value_issues_cached(type, value, path, context, catalog) end)
  end

  defp value_issues_cached(type, value, path, context, catalog) do
    opts = elem(type, tuple_size(type) - 1)

    if is_list(opts) and Keyword.has_key?(opts, :const),
      do: const_issues(opts, value, path),
      else: type |> base_issues(value, path, context, catalog) |> override_message(opts, path)
  end

  # `message:` replaces the text of issues reported on the field itself (not on children).
  defp override_message(issues, opts, path) when is_list(opts) do
    case opts[:message] do
      nil ->
        issues

      message ->
        Enum.map(issues, fn issue ->
          if issue["path"] == path, do: %{issue | "message" => message}, else: issue
        end)
    end
  end

  defp override_message(issues, _opts, _path), do: issues

  defp base_issues({:string, opts}, value, path, _context, _catalog) do
    cond do
      not (is_binary(value) and String.valid?(value)) ->
        [Spec.issue(path, "must be a string")]

      opts[:pattern] && not Regex.match?(regex(opts[:pattern]), value) ->
        [Spec.issue(path, pattern_message(opts))]

      opts[:min] && String.length(value) < opts[:min] ->
        [Spec.issue(path, min_length_message(opts[:min]))]

      true ->
        []
    end
  end

  defp base_issues({:stable_id, _opts}, value, path, _context, _catalog) do
    cond do
      not is_binary(value) -> [Spec.issue(path, "must be a stable ID string")]
      StableIdValidation.valid?(value) -> []
      true -> [Spec.issue(path, "must match stable ID pattern #{StableIdValidation.pattern()}")]
    end
  end

  defp base_issues({:integer, opts}, value, path, _context, _catalog) do
    cond do
      not is_integer(value) -> [Spec.issue(path, type_message_integer(opts))]
      true -> range_issues(value, opts, path, :integer)
    end
  end

  defp base_issues({:number, opts}, value, path, _context, _catalog) do
    cond do
      not is_number(value) -> [Spec.issue(path, "must be a number")]
      true -> range_issues(value, opts, path, :number)
    end
  end

  defp base_issues({:boolean, _opts}, value, path, _context, _catalog),
    do: if(is_boolean(value), do: [], else: [Spec.issue(path, "must be a boolean")])

  defp base_issues({:map, _opts}, value, path, _context, _catalog) do
    cond do
      not is_map(value) -> [Spec.issue(path, "must be a map")]
      true -> []
    end
  end

  defp base_issues({:list, _opts}, value, path, _context, _catalog), do: list_issues(value, path)
  defp base_issues({:json_term, _opts}, _value, _path, _context, _catalog), do: []

  defp base_issues({:null, _opts}, value, path, _context, _catalog),
    do: if(value in [nil, :null], do: [], else: [Spec.issue(path, "must be null")])

  defp base_issues({:enum, source, _opts}, value, path, _context, _catalog) do
    # A literal list of strings needs no resolution when the value is one of them.
    if is_binary(value) and is_list(source) and value in source do
      []
    else
      allowed = vocabulary(source)

      if value in allowed,
        do: [],
        else: [Spec.issue(path, "must be one of #{inspect(allowed)}")]
    end
  end

  defp base_issues({:vector, n, _opts}, value, path, _context, _catalog) do
    if CollectionValidation.proper_list?(value) and length(value) == n and
         Enum.all?(value, &is_number/1),
       do: [],
       else: [Spec.issue(path, "must be a #{vector_word(n)}-element number array")]
  end

  defp base_issues({:list_of, item_type, opts}, value, path, _context, catalog) do
    case list_issues(value, path) do
      [] ->
        count_issues(value, opts, path) ++
          (value
           |> Enum.with_index()
           |> Enum.flat_map(fn {item, index} ->
             if quick_valid?(item_type, item),
               do: [],
               else: item_issues(item_type, item, "#{path}[#{index}]", catalog)
           end))

      issues ->
        issues
    end
  end

  defp base_issues({:map_of, item_type, opts}, value, path, _context, catalog) do
    if is_map(value) do
      key_issues = key_issues(opts[:keys], value, path) ++ key_pattern_issues(opts, value, path)

      key_issues ++
        (value
         |> Enum.sort_by(fn {key, _} -> to_string(key) end)
         |> Enum.flat_map(fn {key, item} ->
           value_issues_cached(item_type, item, "#{path}.#{key}", :field, catalog)
         end))
    else
      [Spec.issue(path, "must be a map")]
    end
  end

  defp base_issues({:object, fields, opts}, value, path, context, catalog) do
    object_issues(
      %Spec{fields: fields, closed: Keyword.get(opts, :closed, false), catalog: catalog},
      value,
      path,
      context,
      :embedded
    )
  end

  defp base_issues({:nested, module, _opts}, value, path, context, _catalog) do
    spec = module.__spec__()

    if is_map(value),
      do: spec |> root_issues(value, path, context, :embedded) |> tag_nested(),
      else: object_issues(spec, value, path, context, :embedded)
  end

  defp base_issues({:contract, name, _opts}, value, path, context, catalog) do
    cond do
      not is_map(value) ->
        [Spec.issue(path, not_object_message(context))]

      true ->
        contract_issues(catalog || Orbital.Artifact.Catalog, name, value, path) |> tag_nested()
    end
  end

  defp base_issues({:one_of, types, _opts}, value, path, context, catalog) do
    if Enum.any?(types, &(value_issues_cached(&1, value, path, context, catalog) == [])),
      do: [],
      else: [Spec.issue(path, "must match one of the declared alternatives")]
  end

  defp item_issues({kind, _, _} = type, item, path, catalog)
       when kind in [:object, :nested, :contract],
       do: value_issues_cached(type, item, path, :row, catalog)

  defp item_issues(type, item, path, catalog),
    do: value_issues_cached(type, item, path, :field, catalog)

  defp list_issues(value, path) do
    cond do
      not is_list(value) -> [Spec.issue(path, "must be a list")]
      not CollectionValidation.proper_list?(value) -> [Spec.issue(path, "must be a proper list")]
      true -> []
    end
  end

  defp count_issues(value, opts, path) do
    cond do
      opts[:min] && length(value) < opts[:min] ->
        [Spec.issue(path, "must contain at least #{opts[:min]} items")]

      opts[:max] && length(value) > opts[:max] ->
        [Spec.issue(path, "must contain at most #{opts[:max]} items")]

      true ->
        []
    end
  end

  defp key_issues(nil, _map, _path), do: []

  defp key_issues(source, map, path) do
    allowed = vocabulary(source)

    map
    |> Map.keys()
    |> Enum.reject(&(&1 in allowed))
    |> Enum.sort()
    |> Enum.map(&Spec.issue("#{path}.#{&1}", "must be one of #{inspect(allowed)}"))
  end

  defp key_pattern_issues(opts, map, path) do
    case opts[:key_pattern] do
      nil ->
        []

      pattern ->
        regex = regex(pattern)

        map
        |> Map.keys()
        |> Enum.reject(&(is_binary(&1) and Regex.match?(regex, &1)))
        |> Enum.map(&to_string/1)
        |> Enum.sort()
        |> Enum.map(&Spec.issue("#{path}.#{&1}", "key must match pattern #{pattern}"))
    end
  end

  # A constant replaces the type checks: any other value is "must equal <const>".
  defp const_issues(opts, value, path) do
    expected = resolve_const(opts[:const])

    cond do
      value == expected -> []
      opts[:const_message] -> [Spec.issue(path, opts[:const_message])]
      true -> [Spec.issue(path, "must equal #{inspect(expected)}")]
    end
  end

  defp range_issues(value, opts, path, kind) do
    min = opts[:min]
    max = opts[:max]

    cond do
      min == 0 and max == nil and value < 0 ->
        [Spec.issue(path, non_negative_message(kind))]

      min && max && (value < min or value > max) ->
        [Spec.issue(path, "must be between #{min} and #{max}")]

      min && value < min ->
        [Spec.issue(path, "must be at least #{min}")]

      max && value > max ->
        [Spec.issue(path, "must be at most #{max}")]

      true ->
        []
    end
  end

  defp pattern_message(opts),
    do:
      if(opts[:pattern] == Orbital.Artifact.Patterns.nonblank(),
        do: "must be a non-empty string",
        else: "must match pattern #{opts[:pattern]}"
      )

  defp min_length_message(1), do: "must be a non-empty string"
  defp min_length_message(min), do: "must be at least #{min} characters"

  defp type_message_integer(opts),
    do: if(opts[:min] == 0, do: "must be a non-negative integer", else: "must be an integer")

  defp non_negative_message(:integer), do: "must be a non-negative integer"
  defp non_negative_message(:number), do: "must be non-negative"

  defp vector_word(3), do: "three"
  defp vector_word(n), do: Integer.to_string(n)

  defp contract_issues(catalog, name, value, path) do
    case catalog.fetch(name) do
      {:ok, module, contract} ->
        module.validate_contract(name, contract, value) |> Enum.map(&reroot(&1, path))

      :error ->
        []
    end
  end

  defp reroot(%{"path" => "$" <> rest} = issue, path), do: %{issue | "path" => path <> rest}
  defp reroot(issue, _path), do: issue
end
