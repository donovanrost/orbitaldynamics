defmodule Orbital.CampaignEvidence.Families.TimelinePreservationReport.Collect do
  @moduledoc """
  The `timeline_preservation_report` artifacts of a mission state or prior plan (planner only). An artifact of that
  contract is itself the report.
  """

  alias Orbital.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `Orbital.CampaignEvidence.Families.Collect`)."
  def declaration do
    %{
      planner: %{
        prior_lists: true,
        keys: Collect.keys(["timeline_preservation_report"]),
        self: {"timeline_preservation_report.v1", :inherit}
      }
    }
  end
end
