defmodule Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferReviewSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "provider_counteroffer_review_summary.v1",
    family: "provider_counteroffer_review_summary",
    version: 1,
    nested_contracts: ["provider_counteroffer_report.v2"]

  import Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferDerivations

  alias Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferRow

  @review_statuses ["clear", "review_required"]

  schema_contract_field()

  field(:model, :string,
    required: true,
    const: "artifact_only_provider_counteroffer_review_summary"
  )

  field(:source_artifact_type, enum(["provider_counteroffer_report.v2"]), required: true)
  field(:counteroffer_count, :integer, required: true, min: 0)
  field(:reviewable_count, :integer, required: true, min: 0)
  field(:counteroffer_review_status, enum(@review_statuses), required: true)
  field(:counteroffer_status_counts, map_of(integer(min: 0)), required: true)
  field(:counteroffer_negotiation_state_counts, map_of(integer(min: 0)), required: true)
  field(:counteroffer_lock_deadline_count, :integer, required: true, min: 0)
  field(:counteroffer_lock_deadline_status_counts, map_of(integer(min: 0)), required: true)
  field(:counteroffer_ids_by_lock_deadline_status, map_of(list_of(:stable_id)), required: true)
  field(:expired_counteroffer_lock_deadline_count, :integer, required: true, min: 0)
  field(:active_counteroffer_lock_deadline_count, :integer, required: true, min: 0)
  field(:missing_counteroffer_lock_deadline_count, :integer, required: true, min: 0)
  field(:review_counteroffer_ids, list_of(:stable_id), required: true)
  field(:rows, list_of(nested(ProviderCounterofferRow)), required: true)
  field(:review_rows, list_of(nested(ProviderCounterofferRow)), required: true)
  field(:assumptions, :map, required: true)
  field(:source, :string)

  field(
    :source_counteroffer_artifact_type,
    enum(["station_calendar_provider.v1", "station_calendar_report.v2"])
  )

  field(:source_artifact_id, :stable_id)
  field(:earliest_counteroffer_lock_deadline_s, :number)
  field(:model_limits, :list)

  # Counts, id lists and the review rows must agree with the rows.
  def semantic_checks(summary, path) do
    rows = rows(summary, "rows")
    review_rows = Enum.filter(rows, &(&1["reviewable"] == true))
    lock_status = "provider_counteroffer_lock_deadline_status"

    []
    |> expect_all(path, summary, [
      {"counteroffer_count", length(rows), "must equal #{length(rows)}"},
      {"reviewable_count", length(review_rows), "must equal #{length(review_rows)}"},
      {"counteroffer_review_status", if(review_rows == [], do: "clear", else: "review_required"),
       "must equal #{if(review_rows == [], do: "clear", else: "review_required")}"},
      {"counteroffer_status_counts", frequency_map(rows, "provider_counteroffer_status")},
      {"counteroffer_negotiation_state_counts",
       frequency_map(rows, "provider_counteroffer_negotiation_state")},
      {"counteroffer_lock_deadline_count",
       numeric_value_count(rows, "provider_counteroffer_lock_deadline_s")},
      {"earliest_counteroffer_lock_deadline_s",
       numeric_value_min(rows, "provider_counteroffer_lock_deadline_s")},
      {"counteroffer_lock_deadline_status_counts", frequency_map(rows, lock_status)},
      {"counteroffer_ids_by_lock_deadline_status", ids_by(rows, lock_status)},
      {"expired_counteroffer_lock_deadline_count", status_count(rows, lock_status, "expired")},
      {"active_counteroffer_lock_deadline_count", status_count(rows, lock_status, "active")},
      {"missing_counteroffer_lock_deadline_count", status_count(rows, lock_status, "missing")},
      {"review_counteroffer_ids", ids(review_rows)},
      {"review_rows", review_rows, "must equal reviewable provider-counteroffer rows"}
    ])
    |> Enum.reverse()
  end
end
