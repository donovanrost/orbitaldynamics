defmodule OrbitalDynamics.Propagators.Registry do
  @moduledoc """
  The catalogue of named propagator backends.

  Every backend is one entry declaring:

    * `:name` - the study-manifest key (`"two_body"`);
    * `:module` - the `OrbitalDynamics.Propagator` implementation;
    * `:validation_id` - the model-validation record that covers it;
    * `:acceptance_tier` - its backend-acceptance tier, or `nil` when it has none;
    * `:package` - the external dependency it needs (`"nx"`), or `nil`;
    * `:selectable` - whether a study manifest may name it (default `true`).

  This package knows only the scalar built-ins. Other packages register their
  backends declaratively: an application lists entries under its own
  `:propagator_backends` application environment key (in `mix.exs`,
  `application: [env: [propagator_backends: [...]]]`) and the registry reads
  that key from every loaded application. Nothing here depends on those
  packages, and no start-up ordering is involved: an entry is visible as soon
  as its application is loaded, which Mix guarantees for every dependency.
  """

  alias OrbitalDynamics.Propagators.{ImplementationKey, J2, J2Drag, TwoBody, TwoBodyDrag}

  @env_key :propagator_backends

  @built_ins [
    [
      name: "two_body",
      module: TwoBody,
      validation_id: "propagator.two_body",
      acceptance_tier: "reference_default"
    ],
    [
      name: "two_body_drag",
      module: TwoBodyDrag,
      validation_id: "propagator.two_body_drag"
    ],
    [
      name: "j2",
      module: J2,
      validation_id: "propagator.j2",
      acceptance_tier: "reference_default"
    ],
    [
      name: "j2_drag",
      module: J2Drag,
      validation_id: "propagator.j2_drag",
      selectable: false
    ]
  ]

  @type entry :: %{
          name: String.t(),
          module: module(),
          validation_id: String.t(),
          acceptance_tier: String.t() | nil,
          package: String.t() | nil,
          selectable: boolean()
        }

  @doc "Every registered backend: the built-ins first, then registered ones in application order."
  @spec all() :: [entry()]
  def all do
    registered =
      Application.loaded_applications()
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()
      |> Enum.flat_map(&Application.get_env(&1, @env_key, []))

    (@built_ins ++ registered)
    |> Enum.map(&normalize/1)
    |> Enum.uniq_by(& &1.name)
  end

  @doc "Backends a study manifest may name."
  @spec selectable() :: [entry()]
  def selectable, do: Enum.filter(all(), & &1.selectable)

  @doc "Manifest names of the selectable backends, sorted."
  @spec names() :: [String.t()]
  def names, do: selectable() |> Enum.map(& &1.name) |> Enum.sort()

  @doc "Resolves a manifest name to its module."
  @spec fetch(String.t()) :: {:ok, module()} | :error
  def fetch(name) when is_binary(name) do
    case Enum.find(selectable(), &(&1.name == name)) do
      %{module: module} -> {:ok, module}
      nil -> :error
    end
  end

  def fetch(_name), do: :error

  @doc "Like `fetch/1` but raises for an unregistered name."
  @spec fetch!(String.t()) :: module()
  def fetch!(name) do
    case fetch(name) do
      {:ok, module} -> module
      :error -> raise ArgumentError, "unknown propagator backend #{inspect(name)}"
    end
  end

  @doc "The entry for a module, given as a module or its implementation-name string."
  @spec entry_for(module() | String.t()) :: {:ok, entry()} | :error
  def entry_for(implementation) do
    with {:ok, key} <- ImplementationKey.normalize(implementation),
         %{} = entry <- Enum.find(all(), &(module_key(&1.module) == key)) do
      {:ok, entry}
    else
      _ -> :error
    end
  end

  @doc "Module => validation record id, for every registered backend."
  @spec validation_ids() :: %{module() => String.t()}
  def validation_ids, do: Map.new(all(), &{&1.module, &1.validation_id})

  @doc "Implementation name (`\"OrbitalDynamics.Propagators.TwoBody\"`) => acceptance tier."
  @spec acceptance_tiers() :: %{String.t() => String.t()}
  def acceptance_tiers do
    for %{acceptance_tier: tier} = entry when is_binary(tier) <- all(), into: %{} do
      {module_key(entry.module), tier}
    end
  end

  @doc "Implementation names of the backends that need the given external package."
  @spec implementations_for_package(String.t()) :: [String.t()]
  def implementations_for_package(package) do
    for %{package: ^package} = entry <- all(), do: module_key(entry.module)
  end

  defp module_key(module) do
    {:ok, key} = ImplementationKey.normalize(module)
    key
  end

  defp normalize(entry) do
    entry = Map.new(entry)

    %{
      name: Map.fetch!(entry, :name),
      module: Map.fetch!(entry, :module),
      validation_id: Map.fetch!(entry, :validation_id),
      acceptance_tier: Map.get(entry, :acceptance_tier),
      package: Map.get(entry, :package),
      selectable: Map.get(entry, :selectable, true)
    }
  end
end
