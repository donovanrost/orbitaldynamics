defmodule OrbitalDynamics.Artifact.Identifier do
  @moduledoc """
  Declared identifiers for modules that appear in artifacts.

  Artifact content and fingerprints never contain Elixir module names, so
  renaming or moving a module cannot change an artifact. A module that is named
  in an artifact declares a stable, lower_snake dotted identifier (for example
  `"two_body"` or `"campaign_planner.v1"`) through an `id/0` function, usually a
  callback of the behaviour the module implements.

  `of/1` resolves the identifier of a module. `encode/1` is the artifact
  encoding of a value that may be a module: modules become identifiers, other
  atoms their string name.
  """

  # Registered process names that are not plugin modules and so cannot declare `id/0`.
  @process_ids %{OrbitalDynamics.ScenarioSupervisor => "scenario_supervisor"}

  @id_pattern ~r/\A[a-z][a-z0-9_]*(\.[a-z0-9][a-z0-9_]*)*\z/

  @doc "Returns the declared identifier of `module`; raises if it declares none."
  @spec of(module()) :: String.t()
  def of(module) when is_atom(module) do
    Code.ensure_loaded(module)

    id =
      cond do
        function_exported?(module, :id, 0) ->
          module.id()

        Map.has_key?(@process_ids, module) ->
          Map.fetch!(@process_ids, module)

        true ->
          raise ArgumentError, "module #{inspect(module)} does not declare an artifact identifier"
      end

    if is_binary(id) and Regex.match?(@id_pattern, id) do
      id
    else
      raise ArgumentError,
            "module #{inspect(module)} declares invalid artifact identifier #{inspect(id)}"
    end
  end

  @doc "True when `value` is an atom that names a loaded or loadable module declaring `id/0`."
  @spec declared?(term()) :: boolean()
  def declared?(value) when is_atom(value) and value not in [nil, true, false] do
    Code.ensure_loaded?(value) and function_exported?(value, :id, 0)
  end

  def declared?(_value), do: false

  @doc """
  The artifact name of an atom: a module's declared identifier, any other atom
  (including `nil` and booleans) its string name. Modules without an identifier raise.
  """
  @spec name(atom()) :: String.t()
  def name(value) when is_atom(value) do
    case Atom.to_string(value) do
      "Elixir." <> _ -> __MODULE__.of(value)
      name -> name
    end
  end

  @doc """
  Encodes an atom for an artifact: `nil` and booleans unchanged, other atoms by `name/1`.
  Non-atoms are returned unchanged.
  """
  @spec encode(term()) :: term()
  def encode(nil), do: nil
  def encode(value) when is_boolean(value), do: value
  def encode(value) when is_atom(value), do: name(value)
  def encode(value), do: value
end
