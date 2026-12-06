defmodule Orbital.Contacts.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_contacts: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Contacts.ContactPlanning.CommandWindow.ReportSpec,
      Orbital.Contacts.ContactPlanning.ContactAllocation.CapacityPackSummarySpec,
      Orbital.Contacts.ContactPlanning.ContactAllocation.ProviderReservationRequestSummarySpec,
      Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec,
      Orbital.Contacts.ContactPlanning.ContactAllocation.ReservationConflictSummarySpec,
      Orbital.Contacts.ContactPlanning.ContactAllocation.StationPressureSummarySpec,
      Orbital.Contacts.ContactPlanning.ContactAllocation.SummarySpec,
      Orbital.Contacts.ContactPlanning.ContactContention.ReportSpec,
      Orbital.Contacts.ContactPlanning.ContactContention.ResolutionReportSpec,
      Orbital.Contacts.ContactPlanning.ContactContention.ResolutionSummarySpec,
      Orbital.Contacts.GroundNetwork.ContactFilter.ReportSpec,
      Orbital.Contacts.ContactPlanning.ContactIntent.Spec,
      Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec,
      Orbital.Contacts.ContactPlanning.RelayDataPath.SummarySpec,
      Orbital.Contacts.ContactPlanning.LinkCapacity.ReportSpec,
      Orbital.Contacts.ContactPlanning.LinkCapacity.SummarySpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.PrecedenceSummarySpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferImportReadinessSummarySpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferPlanImpactSummarySpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferReportSpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferReviewSummarySpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.ProviderSpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.ReportSpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.ReservationHoldImportReadinessSummarySpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.ReservationHoldSummarySpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.ReservationReportSpec,
      Orbital.Contacts.GroundNetwork.StationCalendar.ReservationReviewSummarySpec
    ]
  end
end
