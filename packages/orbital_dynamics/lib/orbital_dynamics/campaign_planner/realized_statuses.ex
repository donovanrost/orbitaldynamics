defmodule OrbitalDynamics.CampaignPlanner.RealizedStatuses do
  @moduledoc false

  @completion ~w(completed executed)
  @failure ~w(missed failed canceled cancelled rejected)
  @feedback_match ~w(matched)

  def completion, do: @completion
  def failure, do: @failure
  def feedback_match, do: @feedback_match
  def all, do: @completion ++ ~w(partial) ++ @failure ++ ~w(delayed)
end
