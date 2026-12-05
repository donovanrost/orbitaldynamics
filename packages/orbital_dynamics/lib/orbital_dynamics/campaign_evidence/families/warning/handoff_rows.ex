defmodule OrbitalDynamics.CampaignEvidence.Families.Warning.HandoffRows do
  @moduledoc "The Cadence import manifest row of a warning review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("warning", "review_warning", "present", has_import: false) ++
          [
            {"activity_id", {:first, ["activity_id", "first_resource_pressure_activity_id"]}},
            {"activity_type",
             {:first, ["activity_type", "first_resource_pressure_activity_type"]}},
            {"ground_station_id",
             {:first, ["ground_station_id", "first_resource_pressure_ground_station_id"]}},
            {"direction", {:first, ["direction", "first_resource_pressure_direction"]}},
            {"station_calendar_entry_id",
             {:first,
              ["station_calendar_entry_id", "first_resource_pressure_station_calendar_entry_id"]}},
            {"station_calendar_provider_id",
             {:first,
              [
                "station_calendar_provider_id",
                "first_resource_pressure_station_calendar_provider_id"
              ]}},
            {"station_calendar_provider_entry_id",
             {:first,
              [
                "station_calendar_provider_entry_id",
                "first_resource_pressure_station_calendar_provider_entry_id"
              ]}},
            {"station_calendar_directions",
             {:first,
              [
                "station_calendar_directions",
                "first_resource_pressure_station_calendar_directions"
              ]}}
          ],
      passthrough: [
        "source",
        "subject_id",
        "branch_id",
        "scenario_id",
        "spacecraft_id",
        "target_id",
        "first_resource_pressure_activity_id",
        "first_resource_pressure_activity_type",
        "first_resource_pressure_kind",
        "first_resource_pressure_starts_at_s",
        "first_resource_pressure_direction",
        "first_resource_pressure_ground_station_id",
        "first_resource_pressure_station_calendar_entry_id",
        "first_resource_pressure_station_calendar_provider_id",
        "first_resource_pressure_station_calendar_provider_entry_id",
        "first_resource_pressure_station_calendar_directions",
        "required_operator_action",
        "reason",
        "severity",
        "operational_feedback_trust_boundary_status",
        "operational_feedback_trust_boundary",
        "operational_feedback_trust_boundaries",
        "operational_feedback_field_trust_boundaries",
        "operational_feedback_input_keys",
        "source_operational_feedback",
        "source_operational_feedback_provenance"
      ]
    }
  end
end
