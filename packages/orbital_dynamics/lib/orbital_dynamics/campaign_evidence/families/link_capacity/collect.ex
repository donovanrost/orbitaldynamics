defmodule OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Collect do
  @moduledoc """
  Link capacity reports (`link_capacity_report.v1`) and relay data path summaries.
  """

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = ~w(
      source_link_capacity_report link_capacity_report
      source_relay_data_path_summary relay_data_path_summary
    )

    summary_keys = ~w(
      link_capacity_summary relay_data_path_summary source_link_capacity_summary
      source_relay_data_path_summary
    )

    %{
      refresh: %{
        direct: ~w(
          source_link_capacity_report link_capacity_report source_link_capacity_summary
          link_capacity_summary source_relay_data_path_summary relay_data_path_summary
        ),
        artifact_fields: [
          :artifact,
          "source_link_capacity_summary",
          "link_capacity_summary",
          "source_relay_data_path_summary",
          "relay_data_path_summary",
          "source_link_capacity_report",
          "link_capacity_report"
        ],
        rules: [
          {:summary,
           %{
             count: "station_count",
             model: "artifact_only_link_capacity_summary",
             contract: "link_capacity_summary.v1"
           }},
          {:summary,
           %{
             count: "route_count",
             model: "artifact_only_relay_data_path_summary",
             contract: "relay_data_path_summary.v1"
           }},
          {:report,
           [
             {:rows, [nil, "link_capacity_report.v1"]},
             {:field_in, "source_summary_schema_contract",
              ["link_capacity_summary.v1", "relay_data_path_summary.v1"]}
           ]}
        ],
        review: %{
          type: "link_capacity_review",
          action: "review_link_capacity",
          rows_key: "source_link_capacity",
          embedded: ["source_link_capacity"],
          defaults: [
            {"ground_station_id", ["ground_station_id", "subject_id"]},
            {"required_downlink_mb", ["required_downlink_mb"]},
            {"selected_downlink_shortfall_mb", ["selected_downlink_shortfall_mb"]},
            {"actual_downlink_shortfall_mb", ["actual_downlink_shortfall_mb"]},
            {"downlink_requirement_status", ["downlink_requirement_status"]},
            {"actual_downlink_requirement_status", ["actual_downlink_requirement_status"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "link_capacity_report.v1",
              "model" => "preserved_link_capacity_rows"
            },
            counts: [
              {"downlink_requirement_status_counts", "downlink_requirement_status"},
              {"actual_downlink_requirement_status_counts", "actual_downlink_requirement_status"}
            ]
          }
        }
      },
      planner: %{
        keys: keys,
        order: :artifact_major,
        report_keys: ~w(link_capacity_report source_link_capacity_report),
        summary_keys: summary_keys,
        summary_embedded: %{}
      }
    }
  end
end
