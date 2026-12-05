defmodule OrbitalDynamics.CampaignEvidence.Families.ProposedContact.HandoffRows do
  @moduledoc """
  The Cadence import manifest row of a proposed contact (not a review row): its own optional
  `cadence_import` object decides the import status.
  """

  alias OrbitalDynamics.CadenceImport.JsonNormalization

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      bind: &bind/1,
      computed: [
        {"id", {:text, ["cadence_import:proposed_contact:", {:first, ["id", {:env, :rank}]}]}},
        {"rank", {:env, :rank}},
        {"import_action", {:const, "import_proposed_contact"}},
        {"import_status", {:map, &import_status/1, {:bound, :cadence_import_status}}},
        {"import_side", {:const, "source"}},
        {"source_review_row_id", {:text, ["proposed_contact:", {:first, ["id", {:env, :rank}]}]}},
        {"source_review_type", {:const, "proposed_contact"}},
        {"source_review_action", {:const, "import_proposed_contact"}},
        {"subject_id", "id"},
        {"activity_id", "id"},
        {"activity_type", {:first, ["type", {:const, "downlink"}]}},
        {"cadence_import_status", {:bound, :cadence_import_status}},
        {"cadence_import_type", {:from, :cadence_import, "activity_type"}},
        {"cadence_import_id", {:from, :cadence_import, "external_id"}},
        {"cadence_import_contract", {:from, :cadence_import, "schema_contract"}},
        {"cadence_import_provider", {:from, :cadence_import, "provider"}},
        {"cadence_import_adapter", {:from, :cadence_import, "adapter"}},
        {"cadence_import_adapter_version", {:from, :cadence_import, "adapter_version"}},
        {"cadence_import_trust_boundary",
         {:first,
          [
            {:from, :cadence_import, "trust_boundary"},
            {:from_path, :cadence_import, ["provenance", "trust_boundary"]}
          ]}},
        {"cadence_import_provenance", {:from, :cadence_import, "provenance"}},
        {"invalid_cadence_import", {:bound, :invalid_cadence_import}},
        {"invalid_cadence_import_reason", {:bound, :invalid_cadence_import_reason}},
        {"source_cadence_import", {:bound, :source_cadence_import}},
        {"has_cadence_import", {:bound, :has_import}},
        {"import_activity_context",
         {:call, :normalize_provider_result_artifact_fields, [{:bound, :activity_context}]}}
      ],
      passthrough: ~w(
        direction ground_station_id scenario_id source_window_id starts_at_s ends_at_s
        estimated_throughput_mb capacity_adjusted_throughput_mb station_availability
        station_contention_status station_calendar_entry_id station_calendar_status
        station_calendar_overlap_count station_calendar_overlap_entry_ids
        station_calendar_overlap_availabilities station_calendar_entry_ambiguous
        station_calendar_ambiguous_entry_count station_calendar_ambiguous_entry_ids
        station_calendar_reservation_overlap_count station_calendar_reservation_ids
        station_calendar_reserved_by station_calendar_reservation_statuses
        station_calendar_reservation_expires_at_s
        station_calendar_trust_boundary_status trust_boundary provenance
        source_station_calendar_entry source_station_calendar_overlaps
      )
    }
  end

  defp bind(contact) do
    raw = Map.get(contact, "cadence_import")
    has_import? = is_map(raw)
    invalid? = Map.has_key?(contact, "cadence_import") and not has_import?
    invalid_shape = %{"invalid_import_shape" => JsonNormalization.encode_json_value(raw)}

    %{
      cadence_import: if(has_import?, do: raw, else: %{}),
      has_import: has_import?,
      cadence_import_status: status(has_import?, invalid?),
      invalid_cadence_import: if(invalid?, do: true),
      invalid_cadence_import_reason: if(invalid?, do: "cadence_import_must_be_object"),
      source_cadence_import: if(invalid?, do: invalid_shape),
      activity_context:
        if(invalid?,
          do:
            contact
            |> Map.delete("cadence_import")
            |> Map.merge(%{
              "invalid_cadence_import" => true,
              "invalid_cadence_import_reason" => "cadence_import_must_be_object",
              "source_cadence_import" => invalid_shape
            }),
          else: contact
        )
    }
  end

  defp status(true, _invalid?), do: "present"
  defp status(_has_import?, true), do: "invalid"
  defp status(_has_import?, _invalid?), do: "missing"

  defp import_status("present"), do: "ready_for_import"
  defp import_status("invalid"), do: "review_required_before_import"
  defp import_status(_status), do: "blocked_missing_cadence_import"
end
