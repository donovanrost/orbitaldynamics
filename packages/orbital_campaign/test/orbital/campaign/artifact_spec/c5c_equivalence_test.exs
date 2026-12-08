defmodule Orbital.Campaign.ArtifactSpec.C5cEquivalenceTest do
  @moduledoc """
  Equivalence of the C5c specs (contact, station, command-window, link, relay and
  provider-counteroffer artifacts) with the hand-written contracts they replaced.

  * The derived JSON Schema equals the checked-in `schemas/<name>.schema.json`.
  * The spec validator agrees with the recorded outcomes of the old validator
    (`test/fixtures/equivalence/<name>.json`, recorded by
    `refactor/scripts/C5c/record_snapshot.exs` before the old code was deleted) on every real
    artifact in `study_results/` and on a generated mutation corpus. Tightening on mutations
    is allowed (the spec enforces what the exported schema already advertised); real artifacts
    must stay valid. See `refactor/SPEC_GUIDE.md`.
  """

  use ExUnit.Case, async: true

  alias Orbital.Artifact.Spec.Equivalence

  import Orbital.Artifact.TestHelpers

  @fixtures Path.expand("../../../fixtures/equivalence", __DIR__)
  @study_results Path.expand("../../../../study_results", __DIR__)
  @schemas Path.expand("../../../../schemas", __DIR__)

  @allow [{:new_stricter, ~r/^(?!base:)/}]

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

  # Artifacts the corpus starts from: a checked-in `<name>.base.json` when study_results holds no
  # real instance, else every instance found in study_results.
  defp base_artifacts(name, spec) do
    base_file = Path.join(@fixtures, "#{name}.base.json")

    if File.exists?(base_file) do
      base_file |> File.read!() |> JSON.decode!()
    else
      Equivalence.find_artifacts(@study_results, &Equivalence.matches?(&1, spec))
    end
  end

  for {name, spec} <- @specs do
    test "#{name}: derived schema equals the checked-in schema file" do
      name = unquote(name)
      {:ok, derived} = Orbital.Artifact.JsonExport.json_schema(name)
      expected = @schemas |> Path.join("#{name}.schema.json") |> File.read!() |> JSON.decode!()

      assert Equivalence.schema_diff(expected, derived |> JSON.encode!() |> JSON.decode!()) == []
    end

    test "#{name}: the aggregate catalogue agrees with the spec itself" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = base_artifacts(name, spec)
      assert artifacts != []

      for artifact <- artifacts do
        assert valid_artifact?(artifact, contract: name) == (spec.issues(artifact, "$") == [])
      end
    end

    test "#{name}: validator agrees with the recorded old validator" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = base_artifacts(name, spec)
      assert artifacts != []

      corpus = Equivalence.corpus(spec, artifacts)
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("#{name}.json") |> Equivalence.read_snapshot!()

      report = Equivalence.compare(old, new, allow: @allow)

      assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
      assert report.total > length(artifacts)

      for {label, outcome} <- new, String.starts_with?(label, "base:") do
        assert outcome["accept"] == old[label]["accept"],
               "real artifact #{label} changed verdict: #{inspect(outcome["issues"])}"
      end
    end
  end
end
