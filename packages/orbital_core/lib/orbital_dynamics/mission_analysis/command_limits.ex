defmodule OrbitalDynamics.MissionAnalysis.CommandLimits do
  @moduledoc """
  Size limits of a declared command-delivery input.

  Shared by the scheduling gate that enforces them and by plan validation, which
  re-checks a plan's inputs against the same numbers without depending on the engine.
  """

  # Computed station contacts for a day-long, multi-spacecraft mission run to hundreds.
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
