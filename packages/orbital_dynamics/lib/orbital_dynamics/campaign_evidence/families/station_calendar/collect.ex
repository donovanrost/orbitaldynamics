defmodule OrbitalDynamics.CampaignEvidence.Families.StationCalendar.Collect do
  @moduledoc """
  Station calendar reports (`station_calendar_report.v1`) and precedence summaries.
  """

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @precedence "station_calendar_precedence_summary.v1"

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    report_keys = Collect.keys(["station_calendar_report"])
    precedence_keys = Collect.keys(["station_calendar_precedence_summary"])
    keys = report_keys ++ precedence_keys

    %{
      refresh: %{
        direct: keys,
        artifact_fields: [:artifact | keys],
        rules: [
          {:as_summary,
           [
             {:field_in, "model", ["artifact_only_station_calendar_precedence_summary"]},
             {:field_in, "schema_contract", [@precedence]}
           ], &Map.put_new(&1, "affected_contacts", [])},
          {:report,
           [
             {:all,
              [
                {:list, ["affected_contacts", "provider_calendar_contention_groups"]},
                {:contract, [nil, "station_calendar_report.v1"]}
              ]},
             {:field_in, "source_summary_schema_contract", [@precedence]}
           ]}
        ],
        review: %{
          type: "station_calendar_review",
          action: "review_station_calendar",
          rows_key: "source_station_calendar_review",
          embedded: ["source_station_calendar_review"],
          defaults: [
            {"contact_id", ["contact_id", "subject_id"]},
            {"contact_type", ["activity_type"]}
          ],
          report: %{
            fields: %{
              "schema_contract" => "station_calendar_report.v1",
              "model" => "preserved_station_calendar_review_rows"
            },
            rows: nil,
            extra: &split_rows/2
          }
        }
      },
      planner: %{
        keys: report_keys,
        order: :key_major,
        fallback: [hd(report_keys)],
        summary_keys: precedence_keys,
        summary_embedded: %{hd(precedence_keys) => precedence_keys}
      }
    }
  end

  defp split_rows(rows, _source) do
    {contention_rows, affected} = Enum.split_with(rows, &provider_contention_row?/1)
    groups = Enum.map(contention_rows, &provider_contention_group/1)

    %{
      "affected_contacts" => affected,
      "affected_contact_count" => length(affected),
      "provider_calendar_contention_groups" => groups,
      "provider_calendar_contention_group_count" => length(groups)
    }
  end

  defp provider_contention_row?(row) do
    is_map(row["source_station_calendar_provider_contention"]) or
      row["provider_calendar_contention_status"] not in [nil, ""]
  end

  @contention_fields ~w(entry_count entry_ids provider_ids provider_entry_ids availabilities
                        directions reservation_ids reserved_by reservation_statuses
                        trust_boundary_statuses)

  defp provider_contention_group(row) do
    embedded =
      case row["source_station_calendar_provider_contention"] do
        %{} = group -> group
        _group -> %{}
      end

    prefixed =
      Map.new(@contention_fields, fn field ->
        {field, row["provider_calendar_contention_" <> field] || row[field]}
      end)

    %{
      "id" => row["subject_id"] || row["id"],
      "provider_calendar_contention_status" => row["provider_calendar_contention_status"],
      "ground_station_id" => row["ground_station_id"],
      "starts_at_s" => row["starts_at_s"],
      "ends_at_s" => row["ends_at_s"],
      "source_station_calendar_entries" => row["source_station_calendar_entries"]
    }
    |> Map.merge(prefixed)
    |> Enum.reduce(embedded, fn {key, value}, group -> Map.put_new(group, key, value) end)
    |> Map.put_new("source_station_calendar_provider_contention", embedded)
    |> Encoding.compact_map()
  end
end
