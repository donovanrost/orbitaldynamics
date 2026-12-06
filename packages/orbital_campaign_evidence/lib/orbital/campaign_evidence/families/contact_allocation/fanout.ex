defmodule Orbital.CampaignEvidence.Families.ContactAllocation.Fanout do
  @moduledoc """
  The branches a contact allocation row fans out to: its own pressure branch, the provider
  reservation request branch, and the contact and resource suppression branches of the
  suppression the row carries.

  A suppression embedded in a row lacks the facts of the row it was derived from; they are filled
  from the row (`@contact_fills`, `@resource_fills`) before the suppression is built like a
  suppressed candidate of the contact filter or resource filter family.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Rows
  alias Orbital.CampaignEvidence.Families.BranchRows
  alias OrbitalDynamics.CampaignEvidence.Families.ContactAllocation
  alias OrbitalDynamics.CampaignEvidence.Families.ContactFilter
  alias OrbitalDynamics.CampaignEvidence.Families.{ProviderReservationRequest, ResourceFilter}
  alias Orbital.CampaignEvidence.ScalarValues

  @status_fields ~w(allocation_status effective_allocation_status review_status approval_status)

  @common_fills [
    {"id", "contact_id"},
    {"contact_id", "contact_id"},
    {"activity_id", "activity_id"},
    {"type", "type"},
    {"activity_type", "activity_type"},
    {"direction", "direction"},
    {"scenario_id", "scenario_id"},
    {"spacecraft_id", "spacecraft_id"},
    {"ground_station_id", {:first, ["ground_station_id", "station_id"]}},
    {"starts_at_s", {:first, ["starts_at_s", "start_s"]}},
    {"ends_at_s", {:first, ["ends_at_s", "end_s"]}},
    {"suppressed_reason", "suppressed_reason"}
  ]

  @contact_fills @common_fills ++
                   Enum.map(
                     ~w(station_reservation_id station_reserved_by station_reservation_status
                        station_reservation_match_status station_calendar_entry_status
                        station_calendar_entry_id required_downlink_mb estimated_throughput_mb
                        planned_throughput_mb throughput_model activity_context source_window_id
                        source_window),
                     &{&1, &1}
                   )

  @resource_fills @common_fills ++
                    Enum.map(
                      ~w(resource_source_quality resource_trust_boundary
                         resource_trust_boundary_status fuel_margin power_margin storage_margin
                         downlink_margin thermal_margin_c spacecraft_available payload_available
                         antenna_available source_resource_summary),
                      &{&1, &1}
                    )

  @doc "The branches of a contact allocation row found at `source_path`."
  def branches(row, source_path) do
    row = normalize(row)

    Orbital.CampaignEvidence.Families.ContactAllocation.Branches.build(row, source_path) ++
      Orbital.CampaignEvidence.Families.ProviderReservationRequest.Branches.build(row, source_path) ++
      suppression(
        row,
        source_path,
        "source_contact_suppression",
        @contact_fills,
        Orbital.CampaignEvidence.Families.ContactFilter.Branches
      ) ++
      suppression(
        row,
        source_path,
        "source_resource_suppression",
        @resource_fills,
        Orbital.CampaignEvidence.Families.ResourceFilter.Branches
      )
  end

  defp suppression(row, source_path, key, fills, family) do
    case row[key] do
      %{} = source when map_size(source) > 0 ->
        source
        |> Encoding.encode_value()
        |> Rows.fill_absent(row, fills)
        |> Map.put_new("approval_status", row["approval_status"])
        |> Map.put("_source_report_trust_boundary", Rows.value(trust_boundary(), row, %{}))
        |> family.build("#{source_path}.#{key}")

      _none ->
        []
    end
  end

  defp trust_boundary do
    BranchRows.trust_boundary([
      ["resource_trust_boundary"],
      ["source_resource_suppression", "resource_trust_boundary"],
      ["source_resource_suppression", "resource_provenance", "trust_boundary"]
    ])
  end

  defp normalize(row) do
    row = Enum.reduce(@status_fields, row, &normalize_status(&2, &1))

    case row do
      %{"policy_decision" => %{} = decision} ->
        Map.put(
          row,
          "policy_decision",
          normalize_status(Encoding.encode_value(decision), "classification")
        )

      _row ->
        row
    end
  end

  defp normalize_status(row, field) do
    case Map.get(row, field) do
      value when value in [nil, ""] -> row
      value -> Map.put(row, field, ScalarValues.normalized_status_token(value))
    end
  end
end
