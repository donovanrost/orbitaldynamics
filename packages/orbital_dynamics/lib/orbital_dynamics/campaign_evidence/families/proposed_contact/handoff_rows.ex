defmodule OrbitalDynamics.CampaignEvidence.Families.ProposedContact.HandoffRows do
  @moduledoc """
  The scheduler handoff manifest row of a proposed contact (not a review row): its own optional
  `scheduler_handoff` object decides the import status.
  """

  alias OrbitalDynamics.HandoffManifest.JsonNormalization

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      bind: &bind/1,
      computed: [
        {"id", {:text, ["scheduler_handoff:proposed_contact:", {:first, ["id", {:env, :rank}]}]}},
        {"rank", {:env, :rank}},
        {"import_action", {:const, "import_proposed_contact"}},
        {"import_status", {:map, &import_status/1, {:bound, :scheduler_handoff_status}}},
        {"import_side", {:const, "source"}},
        {"source_review_row_id", {:text, ["proposed_contact:", {:first, ["id", {:env, :rank}]}]}},
        {"source_review_type", {:const, "proposed_contact"}},
        {"source_review_action", {:const, "import_proposed_contact"}},
        {"subject_id", "id"},
        {"activity_id", "id"},
        {"activity_type", {:first, ["type", {:const, "downlink"}]}},
        {"scheduler_handoff_status", {:bound, :scheduler_handoff_status}},
        {"scheduler_handoff_type", {:from, :scheduler_handoff, "activity_type"}},
        {"scheduler_handoff_id", {:from, :scheduler_handoff, "external_id"}},
        {"scheduler_handoff_contract", {:from, :scheduler_handoff, "schema_contract"}},
        {"scheduler_handoff_provider", {:from, :scheduler_handoff, "provider"}},
        {"scheduler_handoff_adapter", {:from, :scheduler_handoff, "adapter"}},
        {"scheduler_handoff_adapter_version", {:from, :scheduler_handoff, "adapter_version"}},
        {"scheduler_handoff_trust_boundary",
         {:first,
          [
            {:from, :scheduler_handoff, "trust_boundary"},
            {:from_path, :scheduler_handoff, ["provenance", "trust_boundary"]}
          ]}},
        {"scheduler_handoff_provenance", {:from, :scheduler_handoff, "provenance"}},
        {"invalid_scheduler_handoff", {:bound, :invalid_scheduler_handoff}},
        {"invalid_scheduler_handoff_reason", {:bound, :invalid_scheduler_handoff_reason}},
        {"source_scheduler_handoff", {:bound, :source_scheduler_handoff}},
        {"has_scheduler_handoff", {:bound, :has_import}},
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
    raw = Map.get(contact, "scheduler_handoff")
    has_import? = is_map(raw)
    invalid? = Map.has_key?(contact, "scheduler_handoff") and not has_import?
    invalid_shape = %{"invalid_import_shape" => JsonNormalization.encode_json_value(raw)}

    %{
      scheduler_handoff: if(has_import?, do: raw, else: %{}),
      has_import: has_import?,
      scheduler_handoff_status: status(has_import?, invalid?),
      invalid_scheduler_handoff: if(invalid?, do: true),
      invalid_scheduler_handoff_reason: if(invalid?, do: "scheduler_handoff_must_be_object"),
      source_scheduler_handoff: if(invalid?, do: invalid_shape),
      activity_context:
        if(invalid?,
          do:
            contact
            |> Map.delete("scheduler_handoff")
            |> Map.merge(%{
              "invalid_scheduler_handoff" => true,
              "invalid_scheduler_handoff_reason" => "scheduler_handoff_must_be_object",
              "source_scheduler_handoff" => invalid_shape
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
  defp import_status(_status), do: "blocked_missing_scheduler_handoff"
end
