defmodule OrbitalDynamics.MissionAnalysis.PlanValidation.CommandLimits do
  @moduledoc """
  Size limits the independent checker re-applies to a plan's declared command-delivery input.

  Deliberately a separate copy of the engine's `MissionAnalysis.CommandLimits`: the checker is an
  independent N-version implementation and must not depend on the engine. A parity test in
  `orbital_bench` fails if the two sets of numbers drift apart.
  """

  @max_contacts 1000
  @max_calendar 1000
  @max_requirements 100

  @doc "Largest accepted number of declared contacts."
  def max_contacts, do: @max_contacts
  @doc "Largest accepted number of station-calendar intervals."
  def max_calendar, do: @max_calendar
  @doc "Largest accepted number of command prerequisites."
  def max_requirements, do: @max_requirements
end
