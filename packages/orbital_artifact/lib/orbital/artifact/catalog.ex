defmodule Orbital.Artifact.Catalog do
  @moduledoc """
  Per-package artifact catalogues and the runtime resolver that aggregates them.

  ## The behaviour

  A package that owns artifact contracts has exactly one catalogue module
  implementing this behaviour. `c:contract_modules/0` lists the package's
  `Orbital.Artifact.Contract` modules (spec modules, `Spec.Group`s, or
  legacy hand-written contract modules). A catalogue lists only modules of its
  own package.

  ## Registration

  Each package registers its catalogue in its own `mix.exs`, the same way
  packages register propagator backends and model-validation providers:

      def application do
        [extra_applications: [:logger],
         env: [artifact_catalogs: [Orbital.OrbitData.ArtifactCatalog]]]
      end

  No package needs to know which packages sit above it. The resolver reads the
  `:artifact_catalogs` key of every loaded application.

  ## Resolution

  `fetch/1`, `contracts/0`, `validate/2` and `infer/2` operate on the union of
  all registered catalogues. `contract("x.v1")` fields of a spec resolve through
  `fetch/1` when the artifact is validated, so a spec in a low package can nest a
  contract owned by any package that is loaded in the running system. A name
  declared by two catalogues is a configuration error and raises.

  A catalogue may also implement the optional `c:infer/2` to recognise wrapped or
  loosely identified artifacts.
  """

  alias Orbital.Artifact.Contract

  @env_key :artifact_catalogs

  @doc "The contract modules this package owns."
  @callback contract_modules() :: [module()]

  @doc """
  Resolves the contract name (and possibly the unwrapped artifact) for `artifact`.

  Return `:pass` to leave the decision to later catalogues and the default rule.
  """
  @callback infer(artifact :: map(), opts :: keyword()) ::
              {:ok, String.t() | nil, map()} | {:error, term()} | :pass

  @optional_callbacks infer: 2

  @doc "Catalogue modules registered by every loaded application, in application-name order."
  @spec catalogs() :: [module()]
  def catalogs do
    Application.loaded_applications()
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
    |> Enum.flat_map(&Application.get_env(&1, @env_key, []))
    |> Enum.uniq()
    |> Enum.filter(&Code.ensure_loaded?/1)
  end

  @doc "Every registered contract module, in catalogue order."
  @spec modules() :: [module()]
  def modules, do: Enum.flat_map(catalogs(), & &1.contract_modules())

  @doc "Every contract specification by name."
  @spec contracts() :: %{String.t() => map()}
  def contracts, do: index() |> elem(1)

  @doc "Fetches `{:ok, module, spec}` for a contract name, or `:error`."
  @spec fetch(term()) :: {:ok, module(), map()} | :error
  def fetch(name) when is_binary(name) do
    {owners, contracts} = index()

    with {:ok, module} <- Map.fetch(owners, name) do
      {:ok, module, Map.fetch!(contracts, name)}
    end
  end

  def fetch(_name), do: :error

  @doc """
  Exports a registered contract as a JSON Schema document (top-level compatibility export), or
  `:error` for an unknown name. The document carries the generic compatibility and identity
  policies; a package that publishes more (generated-id scopes, its own id base) builds its own
  document from `fetch/1` and `Orbital.Artifact.Spec.JsonSchema.document/2`.
  """
  @spec json_schema(term(), keyword()) :: {:ok, map()} | :error
  def json_schema(name, opts \\ []) do
    with {:ok, _owner, %{"spec_module" => module}} <- fetch(name) do
      defaults = [
        json_schema_draft: "https://json-schema.org/draft/2020-12/schema",
        id_base: "https://orbital-dynamics.local/schemas/",
        title_prefix: "OrbitalDynamics ",
        compatibility_policy: Orbital.Artifact.ExportPolicy.compatibility_policy(),
        identity_policy:
          Orbital.Artifact.ExportPolicy.identity_policy(
            Orbital.Artifact.StableIdValidation.pattern(),
            []
          )
      ]

      {:ok,
       Orbital.Artifact.Spec.JsonSchema.document(module.__spec__(), Keyword.merge(defaults, opts))}
    end
  end

  @doc """
  Validates `artifact` against the requested or inferred contract of any
  registered catalogue. Options as `Orbital.Artifact.Contract.run/4`.
  """
  @spec validate(term(), keyword()) :: {:ok, map()} | {:error, map()}
  def validate(artifact, opts \\ []), do: Contract.run(artifact, opts, &fetch/1, &infer/2)

  @doc """
  Validates `value` as the artifact `name` embedded at `path` of a larger artifact, and
  returns `issues` with the embedded contract's issues (re-rooted at `path`) prepended.

  This is how a hand-written validator of one artifact checks a nested artifact owned by a
  higher package without naming that package's modules: the contract is resolved through the
  registered catalogues at validation time. A name no loaded catalogue registers adds no issues
  (the same behaviour as a `contract/1` field of a spec).
  """
  @spec validate_embedded([map()], String.t(), String.t(), term()) :: [map()]
  def validate_embedded(issues, path, name, value) when is_binary(path) and is_binary(name) do
    case fetch(name) do
      {:ok, module, spec} ->
        module.validate_contract(name, spec, value)
        |> Enum.map(&reroot(&1, path))
        |> Kernel.++(issues)

      :error ->
        issues
    end
  end

  defp reroot(%{"path" => "$" <> rest} = issue, path), do: %{issue | "path" => path <> rest}
  defp reroot(issue, _path), do: issue

  @doc """
  Chooses the contract for `artifact`: the first registered catalogue that
  recognises it, else the `:contract` / `:schema_contract` option, else the
  artifact's own `"schema_contract"`.
  """
  @spec infer(map(), keyword()) :: {:ok, String.t() | nil, map()} | {:error, term()}
  def infer(artifact, opts) do
    Enum.find_value(catalogs(), &infer_with(&1, artifact, opts)) || default_infer(artifact, opts)
  end

  defp infer_with(catalog, artifact, opts) do
    if Code.ensure_loaded?(catalog) and function_exported?(catalog, :infer, 2) do
      case catalog.infer(artifact, opts) do
        :pass -> nil
        result -> result
      end
    end
  end

  defp default_infer(artifact, opts) do
    case Keyword.get(opts, :contract) || Keyword.get(opts, :schema_contract) ||
           Map.get(artifact, "schema_contract") do
      name when is_binary(name) -> {:ok, name, artifact}
      _missing -> {:error, "could not infer schema contract from artifact"}
    end
  end

  # name => owning module, name => spec; cached per set of registered catalogues.
  defp index do
    catalogs = catalogs()
    key = {__MODULE__, catalogs}

    case :persistent_term.get(key, nil) do
      nil ->
        built = build_index(catalogs)
        :persistent_term.put(key, built)
        built

      built ->
        built
    end
  end

  defp build_index(catalogs) do
    modules = Enum.flat_map(catalogs, & &1.contract_modules())

    owners =
      for module <- modules, name <- Map.keys(module.contracts()), reduce: %{} do
        owners ->
          if Map.has_key?(owners, name),
            do: raise(ArgumentError, "contract #{name} is declared by more than one module"),
            else: Map.put(owners, name, module)
      end

    {owners,
     Map.new(owners, fn {name, module} -> {name, Map.fetch!(module.contracts(), name)} end)}
  end
end
