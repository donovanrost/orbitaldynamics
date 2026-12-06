defmodule Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "provider_counteroffer_report.v2",
    family: "provider_counteroffer_report",
    version: 2,
    nested_contracts: ["station_calendar_provider.v1", "station_calendar_report.v2"]

  import Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferDerivations

  alias Orbital.Contacts.GroundNetwork.StationCalendar
  alias Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferRow

  @states {StationCalendar, :capabilities, [], :provider_counteroffer_negotiation_states}
  @actions {StationCalendar, :capabilities, [], :provider_counteroffer_actions}

  schema_contract_field()

  field(
    :model,
    enum([
      "artifact_only_provider_counteroffer_review",
      "preserved_provider_counteroffer_rows",
      "preserved_provider_counteroffer_plan_impact_summary",
      "preserved_provider_counteroffer_import_readiness_summary"
    ]),
    required: true
  )

  field(:source, :string, required: true)

  field(
    :source_artifact_type,
    enum(["station_calendar_provider.v1", "station_calendar_report.v2"]),
    required: true
  )

  field(:source_artifact_id, :stable_id, required: true)
  field(:counteroffer_count, :integer, required: true, min: 0)
  field(:reviewable_count, :integer, required: true, min: 0)
  field(:counteroffer_cost_delta_count, :integer, required: true, min: 0)
  field(:counteroffer_cost_delta_total, :number, required: true)
  field(:counteroffer_lock_deadline_count, :integer, required: true, min: 0)
  field(:counteroffer_status_counts, map_of(integer(min: 0)), required: true)

  field(:counteroffer_negotiation_state_counts, map_of(integer(min: 0)),
    required: true,
    keys: @states
  )

  field(:required_operator_action_counts, map_of(integer(min: 0)),
    required: true,
    keys: @actions
  )

  field(:rows, list_of(nested(ProviderCounterofferRow)), required: true)
  field(:assumptions, :map, required: true)
  field(:earliest_counteroffer_lock_deadline_s, :number)
  field(:model_limits, :list)

  # Counts and aggregates must agree with the rows.
  def semantic_checks(report, path) do
    rows = rows(report, "rows")

    []
    |> expect_all(path, report, [
      {"counteroffer_count", length(rows), "must equal #{length(rows)}"},
      {"reviewable_count", Enum.count(rows, & &1["reviewable"]),
       "must equal #{Enum.count(rows, & &1["reviewable"])}"},
      {"counteroffer_cost_delta_count",
       numeric_value_count(rows, "provider_counteroffer_cost_delta")},
      {"counteroffer_cost_delta_total",
       numeric_value_sum(rows, "provider_counteroffer_cost_delta")},
      {"counteroffer_lock_deadline_count",
       numeric_value_count(rows, "provider_counteroffer_lock_deadline_s")},
      {"earliest_counteroffer_lock_deadline_s",
       numeric_value_min(rows, "provider_counteroffer_lock_deadline_s")},
      {"counteroffer_status_counts", frequency_map(rows, "provider_counteroffer_status")},
      {"counteroffer_negotiation_state_counts",
       frequency_map(rows, "provider_counteroffer_negotiation_state")},
      {"required_operator_action_counts", frequency_map(rows, "required_operator_action")}
    ])
    |> Enum.reverse()
  end
end
