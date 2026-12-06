defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ContactFilterReport do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string,
    required: true,
    description: "Stable executable contract identifier",
    const: "contact_filter_report.v2"

  field :model, :string, required: true, const: "thin_ground_network_availability_filter"
  field :input_candidate_count, :integer, required: true, min: 0
  field :kept_candidate_count, :integer, required: true, min: 0
  field :suppressed_candidate_count, :integer, required: true, min: 0

  field :suppressed_candidates,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.SuppressedCandidates)
        ),
        required: true

  field :assumptions, :object do
    field :execution_boundary, :string,
      required: true,
      const: "artifact_only_no_provider_reservation_or_schedule_mutation"

    field :operator_authority, :string, required: true, const: "not_granted_by_filter"

    field :contact_capacity_value_paths,
          list_of(
            nested(
              Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ContactCapacityValuePaths
            )
          ),
          const: [
            %{"path" => ["capacity_pack_capacity_fraction"], "unit" => "fraction"},
            %{"path" => ["station_capacity_fraction"], "unit" => "fraction"},
            %{"path" => ["capacity_fraction"], "unit" => "fraction"},
            %{"path" => ["capacity_percent"], "unit" => "percent"},
            %{"path" => ["station_capacity_percent"], "unit" => "percent"}
          ]

    field :provider_direction_aliases, map_of(:string),
      const: %{
        "cmd" => "command",
        "commanding" => "command",
        "commands" => "command",
        "dl" => "downlink",
        "down" => "downlink",
        "down_link" => "downlink",
        "downlinking" => "downlink",
        "health" => "health_check",
        "health_check_window" => "health_check",
        "healthcheck" => "health_check",
        "s_band_command" => "command",
        "sband_command" => "command",
        "track" => "tracking",
        "track_ing" => "tracking",
        "tracking_pass" => "tracking",
        "up" => "uplink",
        "up_link" => "uplink"
      }

    field :station_availability_precedence, map_of(integer(min: 0)),
      const: %{
        "available" => 1,
        "maintenance" => 5,
        "reduced_capacity" => 3,
        "reserved" => 4,
        "unavailable" => 5
      }

    field :station_capacity_value_paths,
          list_of(
            nested(
              Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ContactCapacityValuePaths
            )
          ),
          const: [
            %{"path" => ["capacity_pack_capacity_fraction"], "unit" => "fraction"},
            %{"path" => ["station_capacity_fraction"], "unit" => "fraction"},
            %{"path" => ["capacity_fraction"], "unit" => "fraction"},
            %{"path" => ["capacity_percent"], "unit" => "percent"},
            %{"path" => ["station_capacity_percent"], "unit" => "percent"}
          ]

    field :station_unavailable_aliases, list_of(enum(["outage", "down", "offline"])),
      const: ["outage", "down", "offline"]

    field :suppressed_directions, list_of(enum(["downlink", "tracking", "health_check"])),
      const: ["downlink", "tracking", "health_check"]

    field :suppression_reasons,
          list_of(
            enum([
              "invalid_contact_input",
              "provider_counteroffer_review",
              "ground_station_reserved",
              "ground_station_unavailable",
              "ground_station_capacity_zero"
            ])
          ),
          const: [
            "invalid_contact_input",
            "provider_counteroffer_review",
            "ground_station_reserved",
            "ground_station_unavailable",
            "ground_station_capacity_zero"
          ]
  end

  field :duplicate_suppressed_candidate_id_count, :integer, min: 0
  field :duplicate_suppressed_candidate_row_count, :integer, min: 0
  field :invalid_contact_input_count, :integer, min: 0
  field :invalid_contact_input_ids, list_of(:stable_id)

  field :model_limits,
        list_of(
          enum([
            "artifact_level_only",
            "externally_supplied_ground_network",
            "no_provider_reservation",
            "no_schedule_mutation",
            "no_link_budget_model"
          ])
        )

  field :policy, :map

  field :station_calendar_trust_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]

  field :station_reservation_match_status_counts, map_of(integer(min: 0))
  field :suppressed_candidate_ids_by_reason, map_of(list_of(:string))
  field :suppressed_candidate_ids_by_reservation_match_status, map_of(list_of(:string))

  field :suppressed_candidate_ids_by_station_calendar_trust_boundary_status,
        map_of(list_of(:string))

  field :suppression_reason_counts, map_of(integer(min: 0))
end
