defmodule OrbitalDynamics.Contacts.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_contacts: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.Communications.CommandWindow.ReportSpec,
      OrbitalDynamics.Communications.ContactAllocation.CapacityPackSummarySpec,
      OrbitalDynamics.Communications.ContactAllocation.ProviderReservationRequestSummarySpec,
      OrbitalDynamics.Communications.ContactAllocation.ReportSpec,
      OrbitalDynamics.Communications.ContactAllocation.ReservationConflictSummarySpec,
      OrbitalDynamics.Communications.ContactAllocation.StationPressureSummarySpec,
      OrbitalDynamics.Communications.ContactAllocation.SummarySpec,
      OrbitalDynamics.Communications.ContactContention.ReportSpec,
      OrbitalDynamics.Communications.ContactContention.ResolutionReportSpec,
      OrbitalDynamics.Communications.ContactContention.ResolutionSummarySpec,
      OrbitalDynamics.Communications.ContactFilter.ReportSpec,
      OrbitalDynamics.Communications.ContactIntent.Spec,
      OrbitalDynamics.Communications.ContactIntent.SummarySpec,
      OrbitalDynamics.Communications.LinkCapacity.RelayDataPathSummarySpec,
      OrbitalDynamics.Communications.LinkCapacity.ReportSpec,
      OrbitalDynamics.Communications.LinkCapacity.SummarySpec,
      OrbitalDynamics.Communications.StationCalendar.PrecedenceSummarySpec,
      OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferImportReadinessSummarySpec,
      OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferPlanImpactSummarySpec,
      OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferReportSpec,
      OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferReviewSummarySpec,
      OrbitalDynamics.Communications.StationCalendar.ProviderSpec,
      OrbitalDynamics.Communications.StationCalendar.ReportSpec,
      OrbitalDynamics.Communications.StationCalendar.ReservationHoldImportReadinessSummarySpec,
      OrbitalDynamics.Communications.StationCalendar.ReservationHoldSummarySpec,
      OrbitalDynamics.Communications.StationCalendar.ReservationReportSpec,
      OrbitalDynamics.Communications.StationCalendar.ReservationReviewSummarySpec
    ]
  end
end
