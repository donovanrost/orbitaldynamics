defmodule OrbitalDynamics.CampaignEvidence.Families.RiskReview.ReviewRows do
  @moduledoc """
  The operator review row of the risk review family (see `Orbital.Lineage.Rows`). The caller binds the
  values its preamble computed: risk_type.
  """

  import OrbitalDynamics.OperatorReview.RowSupport, only: [review_id: 1]

  @doc "The row spec."
  def spec do
    %{
      computed: [
        {"id",
         {:env_fun,
          fn _row, env -> review_id(["risk", env.source, env.bound.risk_type, env.index]) end}},
        {"review_type", {:const, "risk_explanation"}},
        {"source", {:env, :source}},
        {"subject_id", {:bound, :risk_type}},
        {"action", {:const, "review_risk"}},
        {"required_operator_action", {:const, "review_risk"}},
        {"approval_status", {:const, "operator_review_required"}},
        {"risk_type", {:bound, :risk_type}},
        {"severity", {:env_fun, fn row, _env -> Map.get(row, "severity") end}},
        {"reason", {:env_fun, fn row, env -> Map.get(row, "reason", env.bound.risk_type) end}},
        {"value", {:env_fun, fn row, _env -> Map.get(row, "value") end}},
        {"activity_id", {:first, ["activity_id", "first_resource_pressure_activity_id"]}},
        {"activity_type", {:first, ["activity_type", "first_resource_pressure_activity_type"]}},
        {"ground_station_id",
         {:first, ["ground_station_id", "first_resource_pressure_ground_station_id"]}},
        {"direction", {:first, ["direction", "first_resource_pressure_direction"]}},
        {"station_calendar_entry_id",
         {:first,
          ["station_calendar_entry_id", "first_resource_pressure_station_calendar_entry_id"]}},
        {"station_calendar_provider_id",
         {:first,
          ["station_calendar_provider_id", "first_resource_pressure_station_calendar_provider_id"]}},
        {"station_calendar_provider_entry_id",
         {:first,
          [
            "station_calendar_provider_entry_id",
            "first_resource_pressure_station_calendar_provider_entry_id"
          ]}},
        {"station_calendar_directions",
         {:first,
          ["station_calendar_directions", "first_resource_pressure_station_calendar_directions"]}},
        {"source_window_id",
         {:first, ["source_window_id", "first_resource_pressure_source_window_id"]}},
        {"source_window_type",
         {:first, ["source_window_type", "first_resource_pressure_source_window_type"]}},
        {"source_window", {:first, ["source_window", "first_resource_pressure_source_window"]}},
        {"source_risk", :row}
      ],
      passthrough: ~w(
        branch_id scenario_id spacecraft_id target_id collection_id product_id
        product_ids payload_id instrument_id objective_id objective_type
        objective_status source_objective_status latency_objective max_latency_s
        planned_latency_s required_contacts planned_contacts required_downlink_mb
        planned_downlink_mb contact_result realized_status source_activity_id
        source_activity_ids missed_downlink_activity_id missed_downlink_activity_ids
        feedback_source feedback_scope trust_boundary derivation_reasons
        first_resource_pressure_activity_id first_resource_pressure_activity_type
        first_resource_pressure_kind first_resource_pressure_starts_at_s
        first_resource_pressure_direction first_resource_pressure_ground_station_id
        first_resource_pressure_station_calendar_entry_id
        first_resource_pressure_station_calendar_provider_id
        first_resource_pressure_station_calendar_provider_entry_id
        first_resource_pressure_station_calendar_directions
        first_resource_pressure_capacity_fraction
        first_resource_pressure_source_window_id
        first_resource_pressure_source_window_type first_resource_pressure_source_window
      )
    }
  end
end
