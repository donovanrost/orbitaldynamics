defmodule Orbital.OrbitData.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_orbit_data: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.OrbitData.AcceptedStateContract
    ]
  end

  @doc "Recognises the accepted planning state by its artifact type; anything else passes."
  @impl true
  def infer(
        %{"schema_version" => 1, "artifact_type" => "accepted_planning_state"} = artifact,
        opts
      ) do
    if is_nil(Keyword.get(opts, :contract) || Keyword.get(opts, :schema_contract)),
      do: {:ok, "accepted_planning_state.v1", artifact},
      else: :pass
  end

  def infer(_artifact, _opts), do: :pass
end
