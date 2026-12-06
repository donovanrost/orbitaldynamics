defmodule OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferPlanImpactSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "provider_counteroffer_plan_impact_summary.v1",
    family: "provider_counteroffer_plan_impact_summary",
    version: 1,
    nested_contracts: ["provider_counteroffer_report.v1"]

  import OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferDerivations

  alias OrbitalDynamics.Communications.StationCalendar
  alias OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferRow

  @statuses {StationCalendar, :capabilities, [], :provider_counteroffer_plan_impact_statuses}
  @lock_statuses {StationCalendar, :capabilities, [],
                  :provider_counteroffer_lock_deadline_statuses}

  schema_contract_field()

  field(:model, :string,
    required: true,
    const: "artifact_only_provider_counteroffer_plan_impact_summary"
  )

  field(:source_artifact_type, enum(["provider_counteroffer_report.v1"]), required: true)
  field(:counteroffer_count, :integer, required: true, min: 0)
  field(:reviewable_count, :integer, required: true, min: 0)
  field(:plan_impact_status, enum(@statuses), required: true)
  field(:timing_shift_counteroffer_count, :integer, required: true, min: 0)
  field(:counteroffer_cost_delta_count, :integer, required: true, min: 0)
  field(:counteroffer_cost_delta_total, :number, required: true)

  field(:counteroffer_lock_deadline_status_counts, map_of(integer(min: 0)),
    required: true,
    keys: @lock_statuses
  )

  field(:affected_station_calendar_entry_ids, list_of(:stable_id), required: true)
  field(:affected_provider_entry_ids, list_of(:stable_id), required: true)
  field(:impact_counteroffer_ids, list_of(:stable_id), required: true)
  field(:timing_shift_counteroffer_ids, list_of(:stable_id), required: true)
  field(:cost_delta_counteroffer_ids, list_of(:stable_id), required: true)
  field(:counteroffer_ids_by_lock_deadline_status, map_of(list_of(:stable_id)), required: true)
  field(:rows, list_of(nested(ProviderCounterofferRow)), required: true)
  field(:impact_rows, list_of(nested(ProviderCounterofferRow)), required: true)
  field(:assumptions, :map, required: true)
  field(:source, :string)

  field(
    :source_counteroffer_artifact_type,
    enum(["station_calendar_provider.v1", "station_calendar_report.v1"])
  )

  field(:source_artifact_id, :stable_id)
  field(:model_limits, :list)

  # Counts, id lists and the impact rows must agree with the rows.
  def semantic_checks(summary, path) do
    rows = rows(summary, "rows")
    reviewable_rows = Enum.filter(rows, &(&1["reviewable"] == true))
    timing_shift_rows = timing_shift_rows(rows)
    cost_delta_rows = numeric_rows(rows, "provider_counteroffer_cost_delta")
    lock_status = "provider_counteroffer_lock_deadline_status"
    clear? = reviewable_rows == []

    []
    |> expect_all(path, summary, [
      {"counteroffer_count", length(rows), "must equal #{length(rows)}"},
      {"reviewable_count", length(reviewable_rows), "must equal #{length(reviewable_rows)}"},
      {"plan_impact_status", if(clear?, do: "clear", else: "review_required"),
       "must equal #{if(clear?, do: "clear", else: "review_required")}"},
      {"timing_shift_counteroffer_count", length(timing_shift_rows)},
      {"counteroffer_cost_delta_count", length(cost_delta_rows)},
      {"counteroffer_cost_delta_total",
       numeric_value_sum(rows, "provider_counteroffer_cost_delta")},
      {"counteroffer_lock_deadline_status_counts", frequency_map(rows, lock_status)},
      {"affected_station_calendar_entry_ids", stable_ids(rows, "station_calendar_entry_id")},
      {"affected_provider_entry_ids", stable_ids(rows, "station_calendar_provider_entry_id")},
      {"impact_counteroffer_ids", ids(reviewable_rows)},
      {"timing_shift_counteroffer_ids", ids(timing_shift_rows)},
      {"cost_delta_counteroffer_ids", ids(cost_delta_rows)},
      {"counteroffer_ids_by_lock_deadline_status", ids_by(rows, lock_status)},
      {"impact_rows", reviewable_rows, "must equal reviewable provider-counteroffer rows"}
    ])
    |> Enum.reverse()
  end
end
