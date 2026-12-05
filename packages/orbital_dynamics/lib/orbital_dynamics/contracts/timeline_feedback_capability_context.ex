defmodule OrbitalDynamics.Contracts.TimelineFeedbackCapabilityContext do
  @moduledoc false

  # Campaign half of the timeline capability context: the full capability map of
  # the planned-versus-realized reconciler. Only schema export reads it.
  def timeline_feedback_capabilities, do: OrbitalDynamics.TimelineFeedback.capabilities()
end
