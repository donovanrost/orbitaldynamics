defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "candidate_refresh.v2",
    revision: 2,
    family: "candidate_refresh",
    version: 2,
    nested_contracts: [
      "candidate_activity.v2",
      "refreshed_window.v1",
      "invalidated_candidate.v1",
      "candidate_diff_report.v1",
      "candidate_rejection_report.v2",
      "freshness_report.v1",
      "contact_allocation_report.v2",
      "contact_filter_report.v2",
      "resource_filter_report.v2",
      "refresh_budget_report.v1",
      "candidate_refresh_execution.v2"
    ]

  # The per-report summary schema is data, kept beside the spec.
  @source_reports_schema_path Application.app_dir(
                                :orbital_campaign,
                                "priv/schemas/candidate_refresh_source_reports.schema.json"
                              )
  @external_resource @source_reports_schema_path
  @source_reports_schema Orbital.Artifact.Patterns.read_schema!(@source_reports_schema_path)

  schema_version_field()
  schema_contract_field()
  artifact_type_field()
  field :generated_at, :string, required: true
  field :planner, :string, required: true
  field :refresh_id, :stable_id, required: true
  field :study_id, :stable_id, required: true
  field :snapshot_id, :stable_id, required: true
  field :current_epoch_s, :number, required: true

  field :remaining_horizon, :object, required: true do
    field :starts_at_s, :number, required: true
    field :ends_at_s, :number, required: true
    field :output_step_s, :number, required: true, schema: %{"exclusiveMinimum" => 0}
    field :duration_s, :number, min: 0
    field :schema_contract, :string, const: "remaining_horizon.v1"
  end

  field :accepted_planning_state, :object, required: true do
    field :snapshot_id, :stable_id, required: true
    field :spacecraft_state_count, :integer, required: true, min: 0
    field :accepted_at, :string
    field :maneuver_execution_delta_count, :integer, min: 0
  end

  field :refreshed_windows, :map, required: true

  field :candidate_activities,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.CandidateActivities)
        ),
        required: true

  field :contact_intents,
        list_of(nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ContactIntents)),
        required: true

  field :resource_summaries, list_of(:object), required: true do
    field :schema_contract, :string, required: true, const: "resource_summary.v1"
    field :spacecraft_id, :stable_id, required: true
    field :antenna_available, :boolean
    field :assumptions, :map, schema: %{"additionalProperties" => true}
    field :battery_capacity_wh, :number, min: 0.0
    field :battery_energy_generated_wh, :number, min: 0.0
    field :battery_energy_used_wh, :number, min: 0.0
    field :battery_state_of_charge, :number, min: 0.0, max: 1.0
    field :degraded, :boolean
    field :downlink_capacity_mb, :number, min: 0.0
    field :downlink_margin, :number, min: 0.0, max: 1.0
    field :fuel_margin, :number, min: 0.0, max: 1.0
    field :incompatible_activity_types, list_of(:string)
    field :mode, :string
    field :payload_available, :boolean
    field :power_margin, :number, min: 0.0, max: 1.0
    field :provenance, :map, schema: %{"additionalProperties" => true}
    field :source_quality, :string
    field :spacecraft_available, :boolean
    field :storage_capacity_mb, :number, min: 0.0
    field :storage_margin, :number, min: 0.0, max: 1.0
    field :storage_used_mb, :number, min: 0.0
    field :suppressed_activity_types, list_of(:string)
    field :thermal_margin_c, :number
    field :trust_boundary, :string
  end

  field :invalidated_candidates,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.InvalidatedCandidates)
        ),
        required: true

  field :validation_records,
        list_of(nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ValidationRecords)),
        required: true

  field :warnings, list_of(:string), required: true
  field :assumptions, :map, required: true

  field :provenance, :object, required: true do
    field :run_input_sources, map_of(list_of(:string))

    field :source_reports, :json_term, schema: @source_reports_schema
  end

  field :source_window_lineage,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.SourceWindowLineage)
        ),
        required: true

  field :model_limits,
        list_of(enum({Orbital.CampaignEvidence.CandidateRefresh.ModelLimits, :strings, []})),
        const: {:source, {Orbital.CampaignEvidence.CandidateRefresh.ModelLimits, :strings, []}},
        const_message: "must match candidate refresh model limits"

  field :candidate_diff_report,
        nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.CandidateDiffReport)

  field :contact_allocation_report,
        nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ContactAllocationReport)

  field :contact_filter_report,
        nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ContactFilterReport)

  field :freshness_report, :object do
    field :schema_contract, :string, required: true, const: "freshness_report.v1"

    field :model, :string,
      required: true,
      const: "accepted_snapshot_horizon_and_quality_freshness"

    field :generated_at, :string, required: true
    field :accepted_at, :string, required: true
    field :current_epoch_s, :number, required: true, nullable: true
    field :horizon_starts_at_s, :number, required: true, nullable: true
    field :accepted_snapshot_age_s, :number, required: true, nullable: true
    field :horizon_start_offset_s, :number, required: true, nullable: true
    field :max_snapshot_age_s, :number, required: true
    field :max_horizon_start_offset_s, :number, required: true
    field :status, enum(["current", "stale", "unknown"]), required: true
    field :stale_reasons, list_of(:string), required: true
    field :accepted_state_quality_level, :string
    field :allowed_state_quality_levels, list_of(:string)

    field :model_limits,
          list_of(enum({Orbital.CampaignEvidence.CandidateRefresh.ModelLimits, :strings, []})),
          const: {:source, {Orbital.CampaignEvidence.CandidateRefresh.ModelLimits, :strings, []}},
          const_message: "must match candidate refresh model limits"

    field :state_quality_status, :string
    field :unknown_reasons, list_of(:string)
  end

  field :resource_filter_report,
        nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ResourceFilterReport)

  field :candidate_rejection_report, :map
  field :source_candidate_rejection_report, :map
  field :refresh_budget_report, :map

  field :operational_feedback,
        nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.OperationalFeedback)

  field :candidate_refresh_execution, :object, closed: true do
    field :schema_contract, :string, required: true, const: "candidate_refresh_execution.v2"

    field :bundle_id, :string,
      required: true,
      const: "candidate_refresh.earth_j2_drag_access_eclipse.v2"

    field :execution_mode, :string, required: true, const: "offline_deterministic"

    field :policy_fingerprint, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256()

    field :refresh_id, :stable_id, required: true
    field :study_id, :stable_id, required: true
    field :snapshot_id, :stable_id, required: true
    field :spacecraft_id, :stable_id, required: true
    field :scenario_id, :stable_id, required: true
    field :ground_station_id, :stable_id, required: true

    field :evidence, :object, required: true, closed: true do
      field :scenario_id, :stable_id, required: true
      field :ground_station_id, :stable_id, required: true
      field :trajectory_sample_count, :integer, required: true, min: 2

      field :access_windows_sha256, :string,
        required: true,
        pattern: Orbital.Artifact.Patterns.sha256()

      field :eclipse_intervals_sha256, :string,
        required: true,
        pattern: Orbital.Artifact.Patterns.sha256()

      field :candidate_source_windows_sha256, :string,
        required: true,
        pattern: Orbital.Artifact.Patterns.sha256()
    end

    field :counts, :object, required: true, closed: true do
      field :spacecraft_state_count, :integer, required: true, min: 0
      field :ground_station_count, :integer, required: true, min: 0
      field :trajectory_count, :integer, required: true, min: 0
      field :trajectory_sample_count, :integer, required: true, min: 0
      field :event_result_count, :integer, required: true, min: 0
      field :access_window_count, :integer, required: true, min: 0
      field :eclipse_interval_count, :integer, required: true, min: 0
      field :candidate_activity_count, :integer, required: true, min: 0
      field :downlink_candidate_count, :integer, required: true, min: 0
    end

    field :policies, :object, required: true, closed: true do
      field :propagation, :map, required: true
      field :environment, :map, required: true
      field :access, :map, required: true
      field :eclipse, :map, required: true
    end

    field :external_validation, :object, required: true, closed: true do
      field :dataset, :object, required: true, closed: true do
        field :ref, :string,
          required: true,
          const: Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec.external_dataset()["ref"]

        field :version, :string,
          required: true,
          const:
            Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec.external_dataset()["version"]
      end

      field :validation_scope, :string, required: true, const: "exact_case_propagation_only"
      field :status, :string, required: true, const: "referenced_not_evaluated_by_runner"
    end

    field :model_limits, list_of(:string),
      required: true,
      const: [
        "single_spacecraft_single_station_exact_bundle_only",
        "earth_eci_j2000_tdb_only",
        "positive_horizon_at_most_24_hours",
        "ten_second_output_cadence_and_fixed_rk4_step",
        "fixed_ballistic_properties_for_full_horizon",
        "built_in_offline_environment_providers_only",
        "constant_rate_atmosphere_co_rotation_about_eme2000_z",
        "analytic_sun_without_lunar_occultation",
        "geometric_elevation_without_terrain_or_refraction",
        "access_roots_bounded_on_interpolated_state_only",
        "spherical_earth_eclipse_without_lunar_occultation",
        "access_only_candidate_generation_eclipse_archive_only",
        "external_validation_applies_to_exact_case_only",
        "no_network_config_source_or_campaign_provider_rereads_after_capture",
        "not_flight_certified"
      ]
  end

  field :source_report_timeline_publication_ids, list_of(:stable_id)
  field :source_report_timeline_publication_source_artifact_ids, list_of(:stable_id)
  field :source_report_timeline_publication_supersedes_artifact_ids, list_of(:stable_id)
  field :source_report_timeline_publication_downstream_product_ids, list_of(:stable_id)

  field :source_report_timeline_publication_invalidated_downstream_product_ids,
        list_of(:stable_id)

  field :source_report_timeline_publication_impacted_source_activity_ids, list_of(:stable_id)
  field :source_report_timeline_publication_impacted_source_timeline_ids, list_of(:stable_id)
  field :source_report_timeline_publication_dependent_activity_ids, list_of(:stable_id)
  field :source_report_timeline_publication_dependent_timeline_ids, list_of(:stable_id)
  field :source_report_timeline_publication_source_dependent_activity_ids, list_of(:stable_id)
  field :source_report_timeline_publication_source_dependent_timeline_ids, list_of(:stable_id)

  field :source_report_timeline_publication_replacement_dependent_activity_ids,
        list_of(:stable_id)

  field :source_report_timeline_publication_replacement_dependent_timeline_ids,
        list_of(:stable_id)

  field :source_report_operational_readiness_publication_ids, list_of(:stable_id)
  field :source_report_operational_readiness_source_artifact_ids, list_of(:stable_id)
  field :source_report_operational_readiness_supersedes_artifact_ids, list_of(:stable_id)
  field :source_report_operational_readiness_downstream_product_ids, list_of(:stable_id)

  field :source_report_operational_readiness_invalidated_downstream_product_ids,
        list_of(:stable_id)

  field :source_report_quality_gate_publication_ids, list_of(:stable_id)
  field :source_report_quality_gate_source_artifact_ids, list_of(:stable_id)
  field :source_report_quality_gate_supersedes_artifact_ids, list_of(:stable_id)
  field :source_report_quality_gate_downstream_product_ids, list_of(:stable_id)
  field :source_report_quality_gate_invalidated_downstream_product_ids, list_of(:stable_id)

  field :source_report_timeline_publication_downstream_invalidation_reason_counts,
        map_of(integer(min: 0))

  field :source_report_timeline_publication_source_artifact_type_counts, map_of(integer(min: 0))

  field :source_report_operational_readiness_timeline_publication_source_artifact_type_counts,
        map_of(integer(min: 0))

  field :source_report_quality_gate_timeline_publication_source_artifact_type_counts,
        map_of(integer(min: 0))

  field :source_report_timeline_publication_invalidated_downstream_product_ids_by_reason,
        map_of(list_of(:stable_id))

  field :source_report_operational_readiness_resource_availability_pressure_count, :integer,
    min: 0

  field :source_report_quality_gate_resource_availability_pressure_count, :integer, min: 0

  field :source_report_operational_readiness_resource_availability_reason_counts,
        map_of(integer(min: 0))

  field :source_report_operational_readiness_station_availability_reason_counts,
        map_of(integer(min: 0))

  field :source_report_operational_readiness_resource_blocking_dimension_counts,
        map_of(integer(min: 0))

  field :source_report_quality_gate_resource_availability_reason_counts, map_of(integer(min: 0))
  field :source_report_quality_gate_station_availability_reason_counts, map_of(integer(min: 0))
  field :source_report_quality_gate_resource_blocking_dimension_counts, map_of(integer(min: 0))
  field :source_report_operational_readiness_resource_availability_reason_ids, list_of(:string)
  field :source_report_operational_readiness_station_availability_reason_ids, list_of(:string)
  field :source_report_operational_readiness_unavailable_resource_reason_ids, list_of(:string)
  field :source_report_quality_gate_resource_availability_reason_ids, list_of(:string)
  field :source_report_quality_gate_station_availability_reason_ids, list_of(:string)
  field :source_report_quality_gate_unavailable_resource_reason_ids, list_of(:string)
  # Bridge: the hand validator still owns the cross-field checks.
  # Required-field and type checks are derived, so it is given no required fields.
  def semantic_checks(artifact, _path),
    do:
      Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.Checks.validate(
        [],
        artifact,
        [],
        &Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_report/2,
        &Orbital.Campaign.CandidateRefresh.CandidateRejectionReportSpec.Checks.validate_optional_report/3
      )
end
