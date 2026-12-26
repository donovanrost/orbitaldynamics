defmodule Orbital.Artifact.Spec do
  @moduledoc """
  Declares one artifact once and derives its validator and JSON Schema.

      defmodule MyApp.Report do
        use Orbital.Artifact.Spec,
          contract: "my_report.v1",
          family: "my_report",
          version: 1

        schema_contract_field required: true
        field :id, :stable_id, required: true
        field :status, enum({MyApp.Producer, :statuses, []}), required: true
        field :rows, list_of(:object), required: true do
          field :value, :number, required: true, min: 0
        end

        # Optional: cross-field and replay invariants as a plain function.
        def semantic_checks(artifact, path), do: []
      end

  `use` options:

    * `:contract` (required): contract name, e.g. `"my_report.v1"`. Omit with
      `fragment: true` for a nested object that is not itself a contract.
    * `:family`, `:version`: `artifact_family` and `schema_version` of the contract.
    * `:revision`: positive publication revision within this contract (default 1).
    * `:nested_contracts`: contract names listed under `nested_contracts` and exported
      as `$defs`. Defaults to the contract names referenced by `contract/1` and
      `nested/1` fields, in order of appearance. Set it when the legacy list differs.
    * `:catalog`: optional override (tests only): module with
      `fetch(name) -> {:ok, module, spec} | :error`. By default `contract/1` fields
      resolve through `Orbital.Artifact.Catalog`, the aggregate of every
      registered package catalogue, at validation time. Do not set it in production specs.
    * `:json_boundary`: check the artifact against the JSON safety limits
      (`Orbital.Artifact.JsonSafety`) before any field check; oversized or too deep input
      reports only those errors.
    * `:semantic_checks`: when `semantic_checks/2` runs. `:after_primitives` (default): only
      when every check, including those of nested fields, passed. `:after_own_primitives`:
      also when only `nested/1` / `contract/1` fields reported issues, so cross-field and
      replay checks still report next to a failing embedded artifact. The checks must then
      tolerate invalid nested values (read nested data defensively).
    * `:closed`: reject undeclared keys. `:additional_properties` is `true` unless closed.
    * `:schema_keywords`: extra JSON Schema keywords merged into the object schema
      (e.g. `allOf`/`anyOf` conditions that cannot be derived). Either a keyword list or map
      (fixed at compile time) or a `{module, function, args}` returning one, evaluated each
      time the schema is built (for conditions that depend on a runtime registry).

  Per-field semantic checks: a top-level field may name a check with `check: {module, function}`
  or `check: {module, function, extra_args}`. After the declared (primitive) checks passed, or
  when `semantic_checks: :after_own_primitives` allows, the validator calls
  `module.function(issues, path, value, ...extra_args)` for each such field, with `path` the
  field's path (`"$.field"`), `value` the field's value (`nil` when absent; the function must
  accept that), and `issues` the accumulator it returns extended with its own issues. These
  run after `semantic_checks/2`. The option has no effect on the exported JSON Schema.

  Declarations: `field/2,3,4`, `schema_contract_field/1`, `schema_version_field/0`,
  `artifact_type_field/0`, `model_limits/1`, `assumptions/1`.

  Generated functions: `__spec__/0`, `contracts/0` and `validate_contract/3` (the
  `Orbital.Artifact.Contract` behaviour, so registries accept the module),
  `validate/2` (report form), `issues/2` (raw issue list), `json_schema/0` (inline
  schema) and `json_document/1` (the exported document, see `Spec.JsonSchema`).
  """

  alias Orbital.Artifact.Spec.{JsonSchema, Types, Validator}

  defmodule Field do
    @moduledoc false
    defstruct [
      :name,
      :type,
      required: false,
      nullable: false,
      null_in_schema: false,
      description: nil,
      check: nil,
      schema: %{}
    ]
  end

  defstruct [
    :contract,
    :family,
    :version,
    :module,
    :catalog,
    :nested_contracts,
    :field_index,
    :required_fields,
    :checked_fields,
    revision: 1,
    fields: [],
    closed: false,
    json_boundary: false,
    semantic: :after_primitives,
    fragment: false,
    schema_keywords: %{}
  ]

  @type t :: %__MODULE__{}

  defp normalize_keywords({module, function, args} = lazy)
       when is_atom(module) and is_atom(function) and is_list(args),
       do: lazy

  defp normalize_keywords(keywords),
    do: Map.new(keywords, fn {k, v} -> {to_string(k), v} end)

  defmacro __using__(opts) do
    behaviour =
      if Keyword.get(opts, :fragment, false),
        do: nil,
        else: quote(do: @behaviour(Orbital.Artifact.Contract))

    quote do
      unquote(behaviour)

      import Orbital.Artifact.Spec.Types,
        except: [
          normalize: 1,
          fill_object: 2,
          with_constraints: 2,
          resolve_vocabulary: 1,
          resolve_const: 1
        ]

      import Orbital.Artifact.Spec,
        only: [
          field: 2,
          field: 3,
          field: 4,
          schema_contract_field: 0,
          schema_contract_field: 1,
          schema_version_field: 0,
          artifact_type_field: 0,
          model_limits: 1,
          assumptions: 1,
          issue: 2
        ]

      Module.register_attribute(__MODULE__, :spec_fields, accumulate: false)
      @spec_fields [[]]
      @spec_options unquote(opts)
      @before_compile Orbital.Artifact.Spec
    end
  end

  @doc false
  defmacro __before_compile__(env) do
    options = Module.get_attribute(env.module, :spec_options)
    [fields] = Module.get_attribute(env.module, :spec_fields)
    fragment? = Keyword.get(options, :fragment, false)

    revision = Keyword.get(options, :revision, 1)

    unless is_integer(revision) and revision > 0,
      do: raise(ArgumentError, "invalid schema revision")

    fields = Enum.reverse(fields)
    # Keep publication-only schema overrides out of the runtime lookup table.
    validators = Enum.map(fields, &Map.take(&1, [:name, :required, :nullable, :type]))
    index = Map.new(Enum.with_index(validators), fn {field, i} -> {field.name, {i, field}} end)

    spec =
      Macro.escape(%__MODULE__{
        module: env.module,
        revision: revision,
        contract: Keyword.get(options, :contract),
        family: Keyword.get(options, :family),
        version: Keyword.get(options, :version),
        catalog: Keyword.get(options, :catalog),
        nested_contracts: Keyword.get(options, :nested_contracts),
        closed: Keyword.get(options, :closed, false),
        json_boundary: Keyword.get(options, :json_boundary, false),
        semantic: Keyword.get(options, :semantic_checks, :after_primitives),
        fragment: fragment?,
        fields: fields,
        field_index: if(map_size(index) == length(fields), do: index),
        required_fields: Enum.filter(validators, & &1.required),
        checked_fields: Enum.filter(fields, & &1.check),
        schema_keywords: normalize_keywords(Keyword.get(options, :schema_keywords, []))
      })

    contract_functions =
      if fragment? do
        nil
      else
        quote do
          @impl Orbital.Artifact.Contract
          def contracts, do: Orbital.Artifact.Spec.contracts(__spec__())

          @impl Orbital.Artifact.Contract
          def validate_contract(_name, _contract, artifact), do: issues(artifact, "$")

          @doc "Validates `artifact` and returns `{:ok, report}` or `{:error, report}`."
          def validate(artifact, opts \\ []),
            do:
              Orbital.Artifact.Contract.validate(
                artifact,
                __MODULE__,
                Keyword.put_new(opts, :contract, __spec__().contract)
              )
        end
      end

    quote do
      @doc "The compiled `Orbital.Artifact.Spec` declaration."
      def __spec__, do: unquote(spec)

      @doc "Returns validation issues for `artifact` at `path` (primitive checks, then `semantic_checks/2`)."
      def issues(artifact, path \\ "$"),
        do: Validator.issues(__spec__(), artifact, path)

      @doc "The inline JSON Schema of this spec."
      def json_schema, do: JsonSchema.inline(__spec__())

      @doc "The exported JSON Schema document (wrapper, `$defs`, policies). See `Spec.JsonSchema.document/2`."
      def json_document(opts), do: JsonSchema.document(__spec__(), opts)

      unquote(contract_functions)
    end
  end

  @doc false
  def contracts(%__MODULE__{} = spec) do
    {required, optional} = Enum.split_with(spec.fields, &(&1.required in [true, :standalone]))

    %{
      spec.contract => %{
        "schema_contract" => spec.contract,
        "artifact_family" => spec.family,
        "schema_version" => spec.version,
        "required_fields" => Enum.map(required, & &1.name),
        "optional_fields" => Enum.map(optional, & &1.name),
        "nested_contracts" => nested_contracts(spec),
        "spec_module" => spec.module
      }
    }
  end

  @doc "The contract names a spec nests, as listed under `nested_contracts` in the export."
  def nested_contracts(%__MODULE__{nested_contracts: names}) when is_list(names), do: names

  def nested_contracts(%__MODULE__{fields: fields}) do
    fields |> Enum.flat_map(&referenced_contracts(&1.type)) |> Enum.uniq()
  end

  defp referenced_contracts({:contract, name, _}), do: [name]

  defp referenced_contracts({:nested, module, _}),
    do:
      with(
        %{contract: name} when is_binary(name) <- module.__spec__(),
        do: [name],
        else: (_ -> [])
      )

  defp referenced_contracts({:list_of, type, _}), do: referenced_contracts(type)
  defp referenced_contracts({:map_of, type, _}), do: referenced_contracts(type)

  defp referenced_contracts({:object, fields, _}),
    do: Enum.flat_map(fields, &referenced_contracts(&1.type))

  defp referenced_contracts({:one_of, types, _}),
    do: Enum.flat_map(types, &referenced_contracts/1)

  defp referenced_contracts(_type), do: []

  # --- declaration macros -------------------------------------------------

  @doc "Declares a field. See `Orbital.Artifact.Spec.Types` for types."
  defmacro field(name, type), do: build_field(name, type, [], nil)

  defmacro field(name, type, opts_or_block) do
    if is_list(opts_or_block) and Keyword.has_key?(opts_or_block, :do),
      do: build_field(name, type, [], opts_or_block[:do]),
      else: build_field(name, type, opts_or_block, nil)
  end

  defmacro field(name, type, opts, block),
    do: build_field(name, type, opts, Keyword.fetch!(block, :do))

  defp build_field(name, type, opts, block) do
    quote do
      Orbital.Artifact.Spec.__push__(__MODULE__)
      unquote(block)
      children = Orbital.Artifact.Spec.__pop__(__MODULE__)

      Orbital.Artifact.Spec.__add__(
        __MODULE__,
        unquote(name),
        unquote(type),
        unquote(opts),
        children
      )
    end
  end

  @doc "Declares the `schema_contract` field: a string constant equal to the contract name."
  defmacro schema_contract_field(opts \\ []) do
    quote do
      Orbital.Artifact.Spec.__add__(
        __MODULE__,
        :schema_contract,
        :string,
        Keyword.merge(
          [
            required: true,
            const: @spec_options[:contract],
            description: "Stable executable contract identifier"
          ],
          unquote(opts)
        ),
        []
      )
    end
  end

  @doc "Declares the required `schema_version` constant."
  defmacro schema_version_field do
    quote do
      Orbital.Artifact.Spec.__add__(
        __MODULE__,
        :schema_version,
        :integer,
        [required: true, const: @spec_options[:version], description: "Artifact schema version"],
        []
      )
    end
  end

  @doc "Declares the required `artifact_type` constant (the artifact family)."
  defmacro artifact_type_field do
    quote do
      Orbital.Artifact.Spec.__add__(
        __MODULE__,
        :artifact_type,
        :string,
        [required: true, const: @spec_options[:family]],
        []
      )
    end
  end

  defp check_patterns!(type) do
    for {key, pattern} when key in [:pattern, :key_pattern] <- elem(type, tuple_size(type) - 1),
        not Orbital.Artifact.Patterns.portable?(pattern) do
      raise ArgumentError,
            "#{key} uses a non-portable regex: #{pattern}. Use an explicit ASCII class for character sets."
    end

    case type do
      {kind, inner, _} when kind in [:list_of, :map_of] -> check_patterns!(inner)
      {:one_of, choices, _} -> Enum.each(choices, &check_patterns!/1)
      _ -> :ok
    end
  end

  defp normalize_check(nil), do: nil
  defp normalize_check({module, function}), do: normalize_check({module, function, []})

  defp normalize_check({module, function, args} = check)
       when is_atom(module) and is_atom(function) and is_list(args),
       do: check

  defp normalize_check(other),
    do:
      raise(
        ArgumentError,
        "invalid field check #{inspect(other)}; use {module, function[, args]}"
      )

  @doc """
  Declares the optional `model_limits` field, which must equal the producer's declared
  limits. `source` is `{module, function, args}` or `{module, function, args, key}`.
  """
  defmacro model_limits(source) do
    quote do
      Orbital.Artifact.Spec.__add__(
        __MODULE__,
        :model_limits,
        list_of(:string),
        [const: {:source, unquote(source)}],
        []
      )
    end
  end

  @doc "Declares the optional `assumptions` field, which must equal the producer's declared map."
  defmacro assumptions(source) do
    quote do
      Orbital.Artifact.Spec.__add__(
        __MODULE__,
        :assumptions,
        :map,
        [const: {:source, unquote(source)}],
        []
      )
    end
  end

  @doc "Builds a validation issue (for `semantic_checks/2`)."
  def issue(path, message),
    do: %{"severity" => "error", "path" => path, "message" => message}

  @doc "JSON Pointer for a validation issue on a document rooted at $. Unknown fields identify their containing object."
  def issue_pointer(%{"path" => "$" <> path, "message" => message}, document) do
    path =
      if message == "is not a declared field",
        do: containing_path(document, path, ""),
        else: path

    path
    |> String.replace("~", "~0")
    |> String.replace("/", "~1")
    |> String.replace([".", "["], "/")
    |> String.replace("]", "")
  end

  # An unknown key can itself contain dots, brackets and pointer escapes.
  # Check for the literal suffix before following another declared field.
  defp containing_path(map, "." <> key, prefix) when is_map_key(map, key), do: prefix

  defp containing_path(map, "." <> rest, prefix) when is_map(map) do
    [field | _] = String.split(rest, [".", "["], parts: 2)
    suffix = binary_part(rest, byte_size(field), byte_size(rest) - byte_size(field))
    containing_path(map[field], suffix, prefix <> "." <> field)
  end

  defp containing_path(rows, "[" <> rest, prefix) when is_list(rows) do
    {index, "]" <> suffix} = Integer.parse(rest)
    containing_path(Enum.at(rows, index), suffix, prefix <> "[#{index}]")
  end

  defp containing_path(_, _, prefix), do: prefix

  @doc false
  def __push__(module),
    do:
      Module.put_attribute(module, :spec_fields, [[] | Module.get_attribute(module, :spec_fields)])

  @doc false
  def __pop__(module) do
    [top | rest] = Module.get_attribute(module, :spec_fields)
    Module.put_attribute(module, :spec_fields, rest)
    Enum.reverse(top)
  end

  @doc false
  def __add__(module, name, type, opts, children) do
    type =
      type
      |> Types.normalize()
      |> then(&if(children == [], do: &1, else: Types.fill_object(&1, children)))

    {const_opts, field_opts} =
      {Keyword.take(opts, [
         :min,
         :max,
         :pattern,
         :const,
         :const_message,
         :message,
         :closed,
         :keys,
         :key_pattern
       ]), opts}

    type = Types.with_constraints(type, const_opts)
    check_patterns!(type)
    required? = Keyword.get(field_opts, :required, false)
    # `required: :standalone` -- see `Spec.Validator`

    field = %Field{
      name: to_string(name),
      type: type,
      required: required?,
      nullable: Keyword.get(field_opts, :nullable, required? == false),
      null_in_schema: Keyword.get(field_opts, :nullable) == true,
      description: Keyword.get(field_opts, :description),
      check: normalize_check(Keyword.get(field_opts, :check)),
      schema: Map.new(Keyword.get(field_opts, :schema, []), fn {k, v} -> {to_string(k), v} end)
    }

    [top | rest] = Module.get_attribute(module, :spec_fields)
    Module.put_attribute(module, :spec_fields, [[field | top] | rest])
    :ok
  end
end
