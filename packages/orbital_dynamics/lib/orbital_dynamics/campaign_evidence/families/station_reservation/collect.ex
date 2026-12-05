defmodule OrbitalDynamics.CampaignEvidence.Families.StationReservation.Collect do
  @moduledoc """
  Station reservation reports (`station_reservation_report.v1`) and the review, hold and hold
  import readiness summaries that are preserved as reports.
  """

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CampaignEvidence.Families.StationReservation.HoldSummary

  @readiness_fields ~w(reservation_hold_count import_readiness_status import_classification
                       ready_for_import_count review_required_before_import_count
                       no_import_required_count reservation_hold_import_status_counts
                       reservation_hold_status_counts reservation_hold_expiration_status_counts
                       required_import_action_counts reservation_hold_ids
                       reservation_hold_ids_by_import_status
                       reservation_hold_ids_by_expiration_status reservation_hold_ids_by_status
                       reservation_hold_ids_by_reserved_by
                       reservation_hold_ids_by_required_import_action
                       reservation_hold_ids_by_direction
                       reservation_hold_contact_ids_by_import_status
                       reservation_hold_contact_ids_by_expiration_status
                       reservation_hold_contact_ids_by_direction review_contact_ids assumptions)

  @review_fields ~w(reservation_review_status reservation_expiration_count
                    earliest_reservation_expires_at_s reservation_expiration_status_counts
                    reservation_ids_by_expiration_status review_reservation_ids assumptions)

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    report_keys = Collect.keys(["station_reservation_report"])
    review_keys = Collect.keys(["station_reservation_review_summary"])
    hold_keys = Collect.keys(["station_reservation_hold_summary"])
    readiness_keys = Collect.keys(["station_reservation_hold_import_readiness_summary"])
    keys = report_keys ++ review_keys ++ hold_keys ++ readiness_keys

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:report,
           [
             {:all,
              [
                {:list, ["affected_contacts", "provider_calendar_contention_groups"]},
                {:contract, [nil, "station_reservation_report.v1"]}
              ]}
           ]},
          {:fun, &from_review_summary/1},
          {:fun, &from_hold_summary/1},
          {:fun, &from_readiness_summary/1}
        ]
      },
      planner: %{
        keys: report_keys,
        fallback: [hd(report_keys)],
        summary_keys: review_keys ++ hold_keys ++ readiness_keys,
        summary_embedded: %{hd(hold_keys) => hold_keys, hd(readiness_keys) => readiness_keys}
      }
    }
  end

  defp from_review_summary(summary) do
    if summary["model"] == "artifact_only_station_reservation_review_summary" and
         summary["schema_contract"] in [nil, "station_reservation_review_summary.v1"] and
         is_list(summary["review_rows"]) do
      preserved(
        summary,
        "preserved_station_reservation_review_summary",
        "review_rows",
        @review_fields
      )
      |> Map.put("trust_boundary", Map.get(summary, "trust_boundary"))
      |> compact(summary)
    end
  end

  defp from_hold_summary(summary),
    do: if(HoldSummary.summary?(summary), do: HoldSummary.report(summary))

  defp from_readiness_summary(summary) do
    if summary["model"] == "artifact_only_station_reservation_hold_import_readiness_summary" and
         is_list(summary["import_readiness_rows"]) do
      summary
      |> preserved(
        "preserved_station_reservation_hold_import_readiness_summary",
        "import_readiness_rows",
        @readiness_fields
      )
      |> compact(summary)
    end
  end

  # The report a summary is preserved as: its rows split into affected contacts and provider
  # calendar contention groups, and the named summary fields.
  defp preserved(summary, model, rows_field, fields) do
    {affected, provider} = HoldSummary.split_rows(summary, rows_field)

    %{
      "schema_contract" => "station_reservation_report.v1",
      "model" => model,
      "source" => summary["source"],
      "source_summary_model" => summary["model"],
      "source_summary_schema_contract" => summary["schema_contract"],
      "source_artifact_type" => summary["source_artifact_type"],
      "affected_contacts" => affected,
      "provider_calendar_contention_groups" => provider
    }
    |> Map.merge(Map.new(fields, &{&1, summary[&1]}))
  end

  defp compact(report, summary) do
    report
    |> then(
      &if(summary["provenance"], do: Map.put(&1, "provenance", summary["provenance"]), else: &1)
    )
    |> Encoding.compact_map()
  end
end
