defmodule Orbital.CampaignEvidence.Families.ContactAllocation.Collect do
  @moduledoc """
  Contact allocation reports (`contact_allocation_report.v2`) and their summaries.
  """

  alias Orbital.CampaignEvidence.Families.ContactAllocation

  @doc "The collect declaration of the family (see `Orbital.CampaignEvidence.Families.Collect`)."
  def declaration do
    summary_pairs = [
      {"source_contact_allocation_summary", "contact_allocation_summary"},
      {"source_contact_allocation_station_pressure_summary",
       "contact_allocation_station_pressure_summary"},
      {"source_contact_allocation_reservation_conflict_summary",
       "contact_allocation_reservation_conflict_summary"},
      {"source_contact_allocation_capacity_pack_summary",
       "contact_allocation_capacity_pack_summary"},
      {"source_contact_allocation_provider_reservation_request_summary",
       "contact_allocation_provider_reservation_request_summary"}
    ]

    refresh_keys =
      Enum.flat_map(
        ~w(
      contact_allocation_report contact_allocation_summary
      contact_allocation_station_pressure_summary
      contact_allocation_reservation_conflict_summary
      contact_allocation_capacity_pack_summary
      contact_allocation_provider_reservation_request_summary
    ),
        &["source_" <> &1, &1]
      )

    %{
      refresh: %{
        direct: refresh_keys,
        artifact_fields: [:artifact | refresh_keys],
        rules: [
          {:report, [{:rows, [nil, "contact_allocation_report.v2"]}]},
          {:fun,
           &Orbital.CampaignEvidence.Families.ContactAllocation.Summary.report_from_summary_artifact/1}
        ],
        review: %{
          type: "contact_allocation_review",
          action: "review_contact_allocation",
          rows_key: "source_contact_allocation",
          embedded: ["source_contact_allocation"],
          defaults: [
            {"contact_id", ["contact_id", "activity_id", "subject_id"]},
            {"type", ["activity_type"]},
            {"allocation_status", ["allocation_status"]},
            {"effective_allocation_status", ["effective_allocation_status"]},
            {"review_status", ["review_status"]},
            {"approval_status", ["approval_status"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "contact_allocation_report.v2",
              "model" => "preserved_contact_allocation_rows"
            },
            counts: [
              {"allocation_status_counts", "allocation_status"},
              {"effective_allocation_status_counts", "effective_allocation_status"}
            ]
          }
        }
      },
      planner: %{
        keys: ~w(source_contact_allocation_report contact_allocation_report),
        order: :key_major,
        report_keys: ~w(source_contact_allocation_report contact_allocation_report),
        summary_keys: Enum.flat_map(summary_pairs, &Tuple.to_list/1),
        summary_embedded:
          Map.new(summary_pairs, fn {source, canonical} -> {source, [source, canonical]} end)
      }
    }
  end
end
