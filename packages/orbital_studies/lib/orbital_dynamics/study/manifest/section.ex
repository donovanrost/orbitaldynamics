defmodule OrbitalDynamics.Study.Manifest.Section do
  @moduledoc """
  A top-level manifest section contributed by another package.

  The core manifest owns explicit scenarios, mission plans, campaigns, search and
  Monte Carlo sections. Every other top-level key (for example
  `candidate_refresh`) is a section: a module implementing this behaviour that
  turns its part of the JSON object into scenarios, study metadata and, where it
  supplies them, ground station and target catalogs. Packages register their
  section modules under the `:study_manifest_sections` application environment
  key; `OrbitalDynamics.Study.Manifest.Sections` reads that key from every loaded
  application. The manifest JSON format is unchanged.
  """

  alias OrbitalDynamics.Scenario

  @doc "The top-level manifest key and the study metadata key this section owns."
  @callback key() :: String.t()

  @doc "Scenarios the section contributes, or an empty list when its key is absent."
  @callback scenarios(source :: map(), central_body :: OrbitalDynamics.CentralBody.t()) ::
              {:ok, [Scenario.t()]} | {:error, term()}

  @doc "Study metadata stored under `key/0`, or `nil` when the key is absent."
  @callback metadata(source :: map()) :: {:ok, map() | nil} | {:error, term()}

  @doc """
  Ground stations derived from the section, or `:none` to fall through.

  Called when the manifest has no explicit non-empty `ground_stations` list.
  """
  @callback ground_stations(source :: map()) ::
              {:ok, [OrbitalDynamics.SurfaceSite.t()]} | {:error, term()} | :none

  @doc """
  Targets derived from the section, or `:none` to fall through.

  Called when the manifest has no `campaign` targets.
  """
  @callback targets(source :: map()) ::
              {:ok, [OrbitalDynamics.SurfaceSite.t()]} | {:error, term()} | :none

  @optional_callbacks ground_stations: 1, targets: 1
end
