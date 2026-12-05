defmodule Orbital.Astro.ScenarioSupervisor do
  @moduledoc """
  Registered name of the local scenario task supervisor (started by
  `Orbital.Astro.Application`).

  The module exists so the name can declare an artifact identifier; it has no behaviour.
  """

  @doc "Artifact identifier recorded for the local scenario task supervisor."
  @spec id() :: String.t()
  def id, do: "scenario_supervisor"
end
