defmodule OrbitalDynamics.CampaignEvidence.Families.RiskExplanation.HandoffRows do
  @moduledoc "The Cadence import manifest row of a risk explanation review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("risk", "review_risk", "present", has_import: false) ++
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
            {"station_calendar_directions",
             {:first,
              [
                "station_calendar_directions",
                "first_resource_pressure_station_calendar_directions"
              ]}},
            {"source_window_id",
             {:first, ["source_window_id", "first_resource_pressure_source_window_id"]}},
            {"source_window_type",
             {:first, ["source_window_type", "first_resource_pressure_source_window_type"]}},
            {"source_window",
             {:first, ["source_window", "first_resource_pressure_source_window"]}}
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
        "first_resource_pressure_capacity_fraction",
        "first_resource_pressure_source_window_id",
        "first_resource_pressure_source_window_type",
        "first_resource_pressure_source_window",
        "required_operator_action",
        "reason",
        "risk_type",
        "severity",
        "value",
        "source_risk"
      ]
    }
  end
end
