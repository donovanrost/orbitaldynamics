defmodule Orbital.Campaign.ArtifactSpec.ContactContractsTest do
  @moduledoc """
  Contract tests of the contact, station, command-window, link, relay and provider-counteroffer
  specs.

  * The aggregate catalogue resolves each contract to its spec and agrees with it on every real
    artifact.
  * Every single-field breakage of a real artifact is rejected
    (`Orbital.Artifact.Spec.Mutations`).

  Real artifacts are the instances found in `study_results/`; where it holds no valid one, a
  checked-in `test/fixtures/base_artifacts/<name>.json` or the producer's fixture stands in.
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations
  alias Orbital.Contacts.Validation.StationReservationFixtures

  @base_artifacts Path.expand("../../../fixtures/base_artifacts", __DIR__)
  @study_results Path.expand("../../../../study_results", __DIR__)

  @specs [
    {"command_window_report.v2", Orbital.Contacts.ContactPlanning.CommandWindow.ReportSpec},
    {"contact_filter_report.v2", Orbital.Contacts.GroundNetwork.ContactFilter.ReportSpec},
    {"contact_intent.v2", Orbital.Contacts.ContactPlanning.ContactIntent.Spec},
    {"contact_intent_summary.v2", Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec},
    {"downlink_link_budget.v1", Orbital.Link.DownlinkLinkBudget.Spec},
    {"proposed_contact.v2", Orbital.Campaign.Planner.ProposedContactSpec},
    {"provider_counteroffer_import_readiness_summary.v1",
     Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferImportReadinessSummarySpec},
    {"provider_counteroffer_plan_impact_summary.v1",
     Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferPlanImpactSummarySpec},
    {"provider_counteroffer_report.v2",
     Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferReportSpec},
    {"provider_counteroffer_review_summary.v1",
     Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferReviewSummarySpec},
    {"relay_data_path_summary.v1", Orbital.Contacts.ContactPlanning.RelayDataPath.SummarySpec},
    {"contact_allocation_capacity_pack_summary.v2",
     Orbital.Contacts.ContactPlanning.ContactAllocation.CapacityPackSummarySpec},
    {"contact_allocation_provider_reservation_request_summary.v2",
     Orbital.Contacts.ContactPlanning.ContactAllocation.ProviderReservationRequestSummarySpec},
    {"contact_allocation_report.v2",
     Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec},
    {"contact_allocation_reservation_conflict_summary.v2",
     Orbital.Contacts.ContactPlanning.ContactAllocation.ReservationConflictSummarySpec},
    {"contact_allocation_station_pressure_summary.v2",
     Orbital.Contacts.ContactPlanning.ContactAllocation.StationPressureSummarySpec},
    {"contact_allocation_summary.v2",
     Orbital.Contacts.ContactPlanning.ContactAllocation.SummarySpec},
    {"contact_contention_report.v2",
     Orbital.Contacts.ContactPlanning.ContactContention.ReportSpec},
    {"contact_contention_resolution_report.v2",
     Orbital.Contacts.ContactPlanning.ContactContention.ResolutionReportSpec},
    {"contact_contention_resolution_summary.v2",
     Orbital.Contacts.ContactPlanning.ContactContention.ResolutionSummarySpec},
    {"link_capacity_report.v2", Orbital.Contacts.ContactPlanning.LinkCapacity.ReportSpec},
    {"link_capacity_summary.v2", Orbital.Contacts.ContactPlanning.LinkCapacity.SummarySpec},
    {"station_calendar_precedence_summary.v2",
     Orbital.Contacts.GroundNetwork.StationCalendar.PrecedenceSummarySpec},
    {"station_calendar_provider.v1", Orbital.Contacts.GroundNetwork.StationCalendar.ProviderSpec},
    {"station_calendar_report.v2", Orbital.Contacts.GroundNetwork.StationCalendar.ReportSpec},
    {"station_reservation_hold_import_readiness_summary.v2",
     Orbital.Contacts.GroundNetwork.StationCalendar.ReservationHoldImportReadinessSummarySpec},
    {"station_reservation_hold_summary.v2",
     Orbital.Contacts.GroundNetwork.StationCalendar.ReservationHoldSummarySpec},
    {"station_reservation_report.v2",
     Orbital.Contacts.GroundNetwork.StationCalendar.ReservationReportSpec},
    {"station_reservation_review_summary.v2",
     Orbital.Contacts.GroundNetwork.StationCalendar.ReservationReviewSummarySpec}
  ]

  setup_all do
    found =
      Mutations.find_artifacts_by(
        @study_results,
        Map.new(@specs, fn {name, spec} -> {name, matcher(name, spec)} end)
      )

    {:ok,
     artifacts: Map.new(found, fn {name, real} -> {name, real_or_checked_in(name, real)} end)}
  end

  # `proposed_contact.v2` is the candidate activity that carries it in its `scheduler_handoff`.
  defp matcher("proposed_contact.v2", _spec),
    do: &match?(%{"scheduler_handoff" => %{"schema_contract" => "proposed_contact.v2"}}, &1)

  defp matcher(_name, spec), do: &Mutations.matches?(&1, spec)

  # `study_results/` holds only registry rows for these (no valid instance): the producers'
  # own fixtures stand in.
  defp real_or_checked_in("provider_counteroffer_report.v2", _real),
    do: [StationReservationFixtures.provider_counteroffer_report_fixture()]

  defp real_or_checked_in("station_reservation_report.v2", _real),
    do: [StationReservationFixtures.station_reservation_report_fixture()]

  # A checked-in file replaces whatever `study_results/` holds for the contract.
  defp real_or_checked_in(name, real) do
    file = Path.join(@base_artifacts, "#{name}.json")
    if File.exists?(file), do: file |> File.read!() |> JSON.decode!(), else: real
  end

  for {name, spec} <- @specs do
    test "#{name}: the catalogue resolves the spec and agrees with it on real artifacts",
         %{artifacts: artifacts} do
      name = unquote(name)
      spec = unquote(spec)
      assert {:ok, ^spec, _contract} = Orbital.Artifact.Catalog.fetch(name)

      real = Map.fetch!(artifacts, name)
      assert real != []

      for artifact <- real do
        assert valid_artifact?(artifact, contract: name) == (spec.issues(artifact, "$") == [])
      end

      assert Enum.any?(real, &valid_artifact?(&1, contract: name))
    end

    test "#{name}: every single-field breakage of a real artifact is rejected",
         %{artifacts: artifacts} do
      spec = unquote(spec)
      result = Mutations.check(spec, Map.fetch!(artifacts, unquote(name)))
      assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
      assert result.base != :none
      assert result.total > 0
    end
  end
end
