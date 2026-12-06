defmodule OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferImportReadinessSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "provider_counteroffer_import_readiness_summary.v1",
    family: "provider_counteroffer_import_readiness_summary",
    version: 1,
    nested_contracts: ["provider_counteroffer_report.v2"]

  import OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferDerivations

  alias OrbitalDynamics.Communications.StationCalendar
  alias OrbitalDynamics.Communications.StationCalendar.ProviderCounterofferRow

  @statuses {StationCalendar, :capabilities, [], :provider_counteroffer_import_readiness_statuses}
  @classifications {StationCalendar, :capabilities, [],
                    :provider_counteroffer_import_classifications}

  schema_contract_field()

  field(:model, :string,
    required: true,
    const: "artifact_only_provider_counteroffer_import_readiness_summary"
  )

  field(:source_artifact_type, enum(["provider_counteroffer_report.v2"]), required: true)
  field(:counteroffer_count, :integer, required: true, min: 0)
  field(:reviewable_count, :integer, required: true, min: 0)
  field(:import_readiness_status, enum(@statuses), required: true)
  field(:import_classification, enum(@classifications), required: true)
  field(:ready_for_import_count, :integer, required: true, min: 0)
  field(:review_required_before_import_count, :integer, required: true, min: 0)
  field(:no_import_required_count, :integer, required: true, min: 0)
  field(:counteroffer_status_counts, map_of(integer(min: 0)), required: true)
  field(:counteroffer_negotiation_state_counts, map_of(integer(min: 0)), required: true)
  field(:required_import_action_counts, map_of(integer(min: 0)), required: true)
  field(:provider_counteroffer_import_status_counts, map_of(integer(min: 0)), required: true)
  field(:counteroffer_lock_deadline_status_counts, map_of(integer(min: 0)), required: true)
  field(:counteroffer_ids_by_required_import_action, map_of(list_of(:stable_id)), required: true)
  field(:counteroffer_ids_by_import_status, map_of(list_of(:stable_id)), required: true)
  field(:counteroffer_ids_by_lock_deadline_status, map_of(list_of(:stable_id)), required: true)
  field(:review_counteroffer_ids, list_of(:stable_id), required: true)
  field(:no_import_required_counteroffer_ids, list_of(:stable_id), required: true)
  field(:import_readiness_rows, list_of(nested(ProviderCounterofferRow)), required: true)
  field(:assumptions, :map, required: true)
  field(:source, :string)

  field(
    :source_counteroffer_artifact_type,
    enum(["station_calendar_provider.v1", "station_calendar_report.v2"])
  )

  field(:source_artifact_id, :stable_id)
  field(:model_limits, :list)

  # Counts and id indexes must agree with the import readiness rows.
  def semantic_checks(summary, path) do
    rows = rows(summary, "import_readiness_rows")
    review_rows = Enum.filter(rows, &(&1["reviewable"] == true))
    no_import_rows = Enum.reject(rows, &(&1["reviewable"] == true))
    lock_status = "provider_counteroffer_lock_deadline_status"
    import_status = "provider_counteroffer_import_status"
    clear? = review_rows == []

    []
    |> expect_all(path, summary, [
      {"counteroffer_count", length(rows), "must equal #{length(rows)}"},
      {"reviewable_count", length(review_rows), "must equal #{length(review_rows)}"},
      {"import_readiness_status", if(clear?, do: "clear", else: "review_required"),
       "must equal #{if(clear?, do: "clear", else: "review_required")}"},
      {"import_classification", if(clear?, do: "not_applicable", else: "review_only"),
       "must equal #{if(clear?, do: "not_applicable", else: "review_only")}"},
      {"ready_for_import_count", 0, "must equal 0"},
      {"review_required_before_import_count", length(review_rows)},
      {"no_import_required_count", length(no_import_rows)},
      {"counteroffer_status_counts", frequency_map(rows, "provider_counteroffer_status")},
      {"counteroffer_negotiation_state_counts",
       frequency_map(rows, "provider_counteroffer_negotiation_state")},
      {"required_import_action_counts", frequency_map(rows, "required_operator_action")},
      {"provider_counteroffer_import_status_counts", frequency_map(rows, import_status)},
      {"counteroffer_lock_deadline_status_counts", frequency_map(rows, lock_status)},
      {"counteroffer_ids_by_required_import_action", ids_by(rows, "required_operator_action")},
      {"counteroffer_ids_by_import_status", ids_by(rows, import_status)},
      {"counteroffer_ids_by_lock_deadline_status", ids_by(rows, lock_status)},
      {"review_counteroffer_ids", ids(review_rows)},
      {"no_import_required_counteroffer_ids", ids(no_import_rows)}
    ])
    |> Enum.reverse()
  end
end
