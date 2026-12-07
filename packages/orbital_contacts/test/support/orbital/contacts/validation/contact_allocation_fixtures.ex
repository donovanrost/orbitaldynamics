defmodule Orbital.Contacts.Validation.ContactAllocationFixtures do
  alias Orbital.Evidence

  def contact_allocation_report_fixture_observations do
    "contact_allocation_report.v2"
    |> Evidence.artifact_observations(contact_allocation_report_fixture())
  end

  def contact_allocation_report_fixture do
    read_json!("study_results/contact_allocation_report_v2.json")
  end

  def contact_allocation_summary_fixture_observations do
    "contact_allocation_summary.v2"
    |> Evidence.artifact_observations(
      read_json!("study_results/contact_allocation_summary_v2.json")
    )
  end

  def contact_allocation_capacity_pack_summary_fixture_observations do
    "contact_allocation_capacity_pack_summary.v2"
    |> Evidence.artifact_observations(
      read_json!("study_results/contact_allocation_capacity_pack_summary_v2.json")
    )
  end

  def contact_allocation_reservation_conflict_summary_fixture_observations do
    "contact_allocation_reservation_conflict_summary.v2"
    |> Evidence.artifact_observations(
      read_json!("study_results/contact_allocation_reservation_conflict_summary_v2.json")
    )
  end

  def contact_allocation_station_pressure_summary_fixture_observations do
    "contact_allocation_station_pressure_summary.v2"
    |> Evidence.artifact_observations(
      read_json!("study_results/contact_allocation_station_pressure_summary_v2.json")
    )
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
