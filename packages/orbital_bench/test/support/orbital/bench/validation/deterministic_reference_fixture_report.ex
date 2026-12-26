defmodule Orbital.Bench.Validation.DeterministicReferenceFixtureReport do
  @moduledoc false

  alias Orbital.Evidence

  import Orbital.Studies.Validation.OrbitalReferenceFixtures,
    only: [
      access_fixture_observations: 0,
      atmospheric_drag_fixture_observations: 0,
      eclipse_fixture_observations: 0,
      ground_track_crossing_fixture_observations: 0,
      j2_fixture_observations: 0,
      j2_drag_convergence_fixture_observations: 0,
      target_visibility_fixture_observations: 0,
      two_body_drag_fixture_observations: 0,
      two_body_fixture_observations: 0
    ]

  import Orbital.Replanning.Validation.CampaignArtifactFixtures,
    only: [
      campaign_plan_fixture_observations: 0,
      campaign_repair_fixture_observations: 0,
      campaign_strategy_fixture_observations: 0,
      candidate_refresh_orbit_data_result_artifact_fixture_observations: 0,
      candidate_refresh_result_artifact_fixture_observations: 0,
      ground_track_result_artifact_fixture_observations: 0,
      leo_access_manifest_result_artifact_fixture_observations: 0,
      leo_access_result_artifact_fixture_observations: 0,
      mission_plan_checkout_result_artifact_fixture_observations: 0,
      monte_carlo_result_artifact_fixture_observations: 0,
      raise_apogee_result_artifact_fixture_observations: 0,
      result_artifact_fixture_observations: 0
    ]

  import Orbital.Governance.Validation.PolicyBundleFixtures,
    only: [
      command_contact_policy_bundle_fixture_observations: 0,
      conservative_policy_bundle_fixture_observations: 0,
      contact_command_review_policy_bundle_fixture_observations: 0,
      default_policy_bundle_fixture_observations: 0,
      degraded_payload_guard_policy_bundle_fixture_observations: 0,
      ground_network_policy_bundle_fixture_observations: 0,
      maneuver_authority_policy_bundle_fixture_observations: 0,
      operator_review_queue_policy_bundle_fixture_observations: 0,
      organization_adapter_policy_bundle_fixture_observations: 0,
      policy_bundle_fixture_observations: 0,
      resource_projection_authority_policy_bundle_fixture_observations: 0,
      timeline_protection_policy_bundle_fixture_observations: 0
    ]

  import Orbital.Replanning.Validation.ActivityArtifactFixtures,
    only: [
      activity_template_fixture_observations: 0,
      candidate_activity_fixture_observations: 0,
      plan_delta_fixture_observations: 0,
      planned_activity_fixture_observations: 0,
      realized_activity_fixture_observations: 0,
      subsystem_model_capability_fixture_observations: 0,
      subsystem_model_capability_storage_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.ContactWindowFixtures,
    only: [
      contact_intent_fixture_observations: 0,
      contact_intent_summary_fixture_observations: 0,
      refreshed_window_fixture_observations: 0,
      source_window_lineage_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.StateManeuverFixtures,
    only: [
      maneuver_execution_delta_fixture_observations: 0,
      maneuver_recommendation_fixture_observations: 0,
      realized_state_snapshot_fixture_observations: 0,
      remaining_horizon_fixture_observations: 0,
      spacecraft_state_estimate_fixture_observations: 0
    ]

  import Orbital.Optimization.Validation.PolicyEvidenceFixtures,
    only: [
      backend_acceptance_policy_fixture_observations: 0,
      validation_check_fixture_observations: 0,
      validation_record_fixture_observations: 0,
      validation_tolerance_policy_fixture_observations: 0
    ]

  import Orbital.Timeline.Validation.TimelineActivityStateFixtures,
    only: [
      timeline_activity_approval_state_fixture_observations: 0,
      timeline_activity_lifecycle_state_fixture_observations: 0,
      timeline_activity_precondition_summary_fixture_observations: 0,
      timeline_activity_state_fixture_observations: 0,
      timeline_activity_status_state_fixture_observations: 0,
      timeline_lifecycle_state_summary_fixture_observations: 0
    ]

  import Orbital.Timeline.Validation.TimelinePreservationFixtures,
    only: [
      timeline_dependency_impact_summary_fixture_observations: 0,
      timeline_diff_summary_fixture_observations: 0,
      timeline_integrity_report_fixture_observations: 0,
      timeline_preservation_report_fixture_observations: 0,
      timeline_preservation_status_fixture_observations: 0,
      timeline_publication_summary_fixture_observations: 0
    ]

  import Orbital.Timeline.Validation.TimelineTransitionFixtures,
    only: [
      timeline_transition_application_report_fixture_observations: 0,
      timeline_transition_application_selected_integrity_fixture_observations: 0,
      timeline_transition_application_selected_integrity_summary_fixture_observations: 0,
      timeline_transition_application_summary_fixture_observations: 0
    ]

  import Orbital.Replanning.Validation.TimelineHandoffFixtures,
    only: [
      scheduler_handoff_manifest_fixture_observations: 0,
      timeline_diff_report_fixture_observations: 0,
      timeline_feedback_report_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.OperationalPlanningFixtures,
    only: [
      command_window_report_fixture_observations: 0,
      constraint_report_fixture_observations: 0,
      operational_timeline_report_fixture_observations: 0
    ]

  import Orbital.Contacts.Validation.ProviderCapacityPackFixtures,
    only: [
      contact_allocation_capacity_pack_report_fixture_observations: 0,
      contact_allocation_provider_reservation_request_summary_fixture_observations: 0
    ]

  import Orbital.Contacts.Validation.ContactContentionFixtures,
    only: [
      contact_contention_cross_station_fixture_observations: 0,
      contact_contention_report_fixture_observations: 0,
      contact_contention_resolution_report_fixture_observations: 0,
      contact_contention_resolution_summary_fixture_observations: 0,
      contact_filter_report_fixture_observations: 0
    ]

  import Orbital.Contacts.Validation.LinkCapacityFixtures,
    only: [
      link_capacity_report_fixture_observations: 0,
      link_capacity_summary_fixture_observations: 0,
      relay_data_path_summary_fixture_observations: 0
    ]

  import Orbital.Studies.Validation.DecisionSupportFixtures,
    only: [
      maneuver_review_report_fixture_observations: 0,
      monte_carlo_reproducibility_report_fixture_observations: 0,
      pareto_frontier_report_fixture_observations: 0
    ]

  import Orbital.Resources.Validation.ResourceProjectionFixtures,
    only: [
      resource_projection_flow_summary_fixture_observations: 0,
      resource_projection_report_fixture_observations: 0
    ]

  import Orbital.Replanning.Validation.ResourceSafetyFixtures,
    only: [
      scheduler_handoff_resource_projection_battery_handoff_fixture_observations: 0,
      operator_review_resource_projection_battery_handoff_fixture_observations: 0,
      resource_filter_stale_margin_fixture_observations: 0,
      resource_projection_battery_handoff_fixture_observations: 0,
      resource_projection_stale_margin_fixture_observations: 0
    ]

  import Orbital.Resources.Validation.ResourceSummaryFixtures,
    only: [
      resource_filter_report_fixture_observations: 0,
      resource_filter_summary_fixture_observations: 0,
      resource_summary_fixture_observations: 0
    ]

  import Orbital.Replanning.Validation.ObjectiveScoringFixtures,
    only: [
      objective_satisfaction_report_fixture_observations: 0,
      objective_tradeoff_report_fixture_observations: 0,
      ranking_comparison_report_fixture_observations: 0,
      score_term_report_fixture_observations: 0
    ]

  import Orbital.Bench.Validation.SchemaCompatibilityFixtures,
    only: [
      schema_migration_future_contract_fixture_observations: 0,
      schema_migration_report_fixture_observations: 0,
      schema_validation_batch_report_fixture_observations: 0,
      schema_validation_report_fixture_observations: 0
    ]

  import Orbital.Contacts.Validation.StationReservationFixtures,
    only: [
      checked_in_station_calendar_report_fixture_observations: 0,
      provider_counteroffer_import_readiness_summary_fixture_observations: 0,
      provider_counteroffer_plan_impact_summary_fixture_observations: 0,
      provider_counteroffer_report_fixture_observations: 0,
      provider_counteroffer_review_summary_fixture_observations: 0,
      station_calendar_precedence_summary_fixture_observations: 0,
      station_calendar_provider_fixture_observations: 0,
      station_calendar_report_fixture_observations: 0,
      station_reservation_hold_import_readiness_summary_fixture_observations: 0,
      station_reservation_hold_summary_fixture_observations: 0,
      station_reservation_report_fixture_observations: 0,
      station_reservation_review_summary_fixture_observations: 0
    ]

  import Orbital.Optimization.Validation.ModelAcceptanceFixtures,
    only: [
      model_acceptance_report_fixture_observations: 0,
      validation_safety_case_summary_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.CandidateRefreshBaseFixtures,
    only: [
      candidate_refresh_fixture_observations: 0,
      candidate_refresh_resource_provenance_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.CandidateRefreshContactReplayFixtures,
    only: [
      candidate_refresh_contact_contention_challenge_fixture_observations: 0,
      candidate_refresh_contact_intent_direction_fixture_observations: 0
    ]

  import Orbital.Replanning.Validation.CandidateRefreshReadinessReplayFixtures,
    only: [
      candidate_refresh_candidate_scoped_quality_gate_selection_challenge_fixture_observations: 0,
      candidate_refresh_candidate_scoped_readiness_selection_challenge_fixture_observations: 0,
      candidate_refresh_operational_readiness_fixture_observations: 0,
      candidate_refresh_operational_readiness_selection_challenge_fixture_observations: 0,
      candidate_refresh_quality_gate_fixture_observations: 0,
      candidate_refresh_quality_gate_unavailable_resource_selection_challenge_fixture_observations:
        0,
      candidate_refresh_resource_projection_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.CandidateRefreshTimelineReplayFixtures,
    only: [
      candidate_refresh_timeline_activity_lifecycle_fixture_observations: 0,
      candidate_refresh_timeline_activity_precondition_fixture_observations: 0,
      candidate_refresh_timeline_lifecycle_state_fixture_observations: 0,
      candidate_refresh_timeline_transition_application_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.CandidateRefreshPlanningFeedbackReplayFixtures,
    only: [
      candidate_refresh_constraint_fixture_observations: 0,
      candidate_refresh_objective_gap_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.CandidateRefreshCapacityFilterReplayFixtures,
    only: [
      candidate_refresh_link_capacity_fixture_observations: 0,
      candidate_refresh_resource_filter_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.CandidateRefreshFilterRejectionReplayFixtures,
    only: [
      candidate_refresh_candidate_rejection_fixture_observations: 0,
      candidate_refresh_contact_filter_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.CandidateRefreshFreshnessBudgetReplayFixtures,
    only: [
      candidate_refresh_freshness_fixture_observations: 0,
      candidate_refresh_refresh_budget_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.CandidateRefreshStationAllocationReplayFixtures,
    only: [
      candidate_refresh_contact_allocation_contradiction_fixture_observations: 0,
      candidate_refresh_contact_allocation_resource_selection_challenge_fixture_observations: 0,
      candidate_refresh_station_calendar_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.CandidateStateFixtures,
    only: [
      accepted_planning_state_fixture_observations: 0,
      accepted_planning_state_oem_fixture_observations: 0,
      accepted_planning_state_opm_fixture_observations: 0,
      candidate_diff_row_fixture_observations: 0,
      candidate_rejection_report_fixture_observations: 0
    ]

  import Orbital.Bench.Validation.PlanningInputFixtures,
    only: [
      campaign_request_lint_fixture_observations: 0,
      capability_catalog_fixture_observations: 0,
      environment_model_capability_constant_earth_rotation_fixture_observations: 0,
      environment_model_capability_analytic_sun_fixture_observations: 0,
      environment_provider_capability_constant_earth_rotation_fixture_observations: 0,
      environment_provider_capability_exponential_atmosphere_fixture_observations: 0,
      environment_provider_capability_analytic_sun_fixture_observations: 0,
      environment_provider_capability_tabular_earth_orientation_fixture_observations: 0
    ]

  import Orbital.Replanning.Validation.CandidateStrategyFixtures,
    only: [
      branch_comparison_report_fixture_observations: 0,
      invalidated_candidate_fixture_observations: 0,
      optimizer_contract_fixture_observations: 0,
      proposed_contact_fixture_observations: 0,
      strategy_branch_fixture_observations: 0,
      strategy_recommendation_fixture_observations: 0
    ]

  import Orbital.Bench.Validation.BenchmarkFixtures,
    only: [
      distributed_chunk_benchmark_fixture_observations: 0,
      distributed_concurrency_benchmark_fixture_observations: 0,
      distributed_diagnostic_benchmark_fixture_observations: 0,
      distributed_monte_carlo_chunked_benchmark_fixture_observations: 0,
      distributed_monte_carlo_scaling_benchmark_fixture_observations: 0,
      monte_carlo_scaling_benchmark_fixture_observations: 0,
      nx_study_benchmark_fixture_observations: 0,
      study_benchmark_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.CoreRunReportFixtures,
    only: [
      candidate_diff_report_fixture_observations: 0,
      execution_report_fixture_observations: 0,
      freshness_report_fixture_observations: 0,
      refresh_budget_report_fixture_observations: 0,
      validation_reference_report_fixture_observations: 0
    ]

  import Orbital.Studies.Validation.ManifestFixtures,
    only: [
      manifest_field_reference_fixture_observations: 0,
      study_manifest_lint_fixture_observations: 0
    ]

  import Orbital.Governance.Validation.PolicyDecisionFixtures,
    only: [
      approval_requirement_fixture_observations: 0,
      policy_decision_fixture_observations: 0
    ]

  import Orbital.Replanning.Validation.ResourcePressureHandoffFixtures,
    only: [
      scheduler_handoff_resource_pressure_fixture_observations: 0,
      operational_readiness_resource_pressure_fixture_observations: 0,
      operator_review_resource_pressure_fixture_observations: 0,
      quality_gate_resource_pressure_fixture_observations: 0
    ]

  import Orbital.Contacts.Validation.ContactAllocationFixtures,
    only: [
      contact_allocation_capacity_pack_summary_fixture_observations: 0,
      contact_allocation_report_fixture_observations: 0,
      contact_allocation_reservation_conflict_summary_fixture_observations: 0,
      contact_allocation_station_pressure_summary_fixture_observations: 0,
      contact_allocation_summary_fixture_observations: 0
    ]

  import Orbital.Replanning.Validation.OperationalReadinessFixtures,
    only: [
      operational_execution_boundary_summary_fixture_observations: 0,
      operational_import_eligibility_summary_fixture_observations: 0,
      operational_readiness_gate_summary_fixture_observations: 0,
      operational_readiness_report_fixture_observations: 0,
      operator_review_package_fixture_observations: 0
    ]

  import Orbital.Replanning.Validation.QualityGateFixtures,
    only: [
      operational_quality_gate_import_readiness_summary_fixture_observations: 0,
      operational_quality_gate_operator_training_summary_fixture_observations: 0,
      operational_quality_gate_schema_validation_summary_fixture_observations: 0,
      operational_quality_gate_summary_fixture_observations: 0,
      operational_quality_gate_unavailable_resource_summary_checked_in_observations: 0,
      operational_quality_gate_unavailable_resource_summary_fixture_observations: 0,
      quality_gate_report_fixture_observations: 0
    ]

  import Orbital.Campaign.Validation.Level5ContractFixtures,
    only: [
      authority_context_fixture_observations: 0,
      campaign_plan_search_trace_fixture_observations: 0,
      candidate_refresh_execution_fixture_observations: 0,
      downlink_link_budget_fixture_observations: 0,
      local_search_optimization_certificate_fixture_observations: 0,
      resource_state_trace_fixture_observations: 0,
      study_checkpoint_fixture_observations: 0,
      timeline_revision_fixture_observations: 0
    ]

  def build do
    {:ok, leo} = Orbital.Evidence.ExternalTruth.OrekitLeoCase.verify()
    {:ok, trajectory_report} = Orbital.Evidence.ExternalTruth.ItrfMissionBaseline.verify()

    {:ok, envelope} = Orbital.Evidence.ExternalTruth.OrekitJ2DragEnvelope.trajectory_comparison()
    catalog = Orbital.Components.Catalog.snapshot!()

    design =
      Application.app_dir(:orbital_components, "priv/examples/spacecraft_design.json")
      |> File.read!()
      |> Orbital.Components.Catalog.decode!()

    {:ok, compilation} = Orbital.MissionReference.Design.compile(design, catalog)
    avoidance = File.read!("study_results/avoidance_trade_report_v1.json") |> JSON.decode!()
    screening = File.read!("study_results/conjunction_screening_report_v4.json") |> JSON.decode!()
    model_report = File.read!("study_results/model_validation_report.json") |> JSON.decode!()

    od = od_products()

    Evidence.reference_fixture_report(%{
      "fixture.event.access.equator_overhead_120s" => access_fixture_observations(),
      "fixture.event.eclipse.cylindrical_shadow_120s" => eclipse_fixture_observations(),
      "fixture.event.target_visibility.equator_overhead_120s" =>
        target_visibility_fixture_observations(),
      "fixture.event.ground_track.latitude_equator_60s" =>
        ground_track_crossing_fixture_observations(),
      "fixture.artifact.accepted_planning_state.oem" =>
        accepted_planning_state_oem_fixture_observations(),
      "fixture.artifact.accepted_planning_state.opm" =>
        accepted_planning_state_opm_fixture_observations(),
      "fixture.artifact.accepted_planning_state.simple" =>
        accepted_planning_state_fixture_observations(),
      "fixture.artifact.activity_template.v1" => activity_template_fixture_observations(),
      "fixture.artifact.approval_requirement.v2" => approval_requirement_fixture_observations(),
      "fixture.artifact.backend_acceptance_policy.v1" =>
        backend_acceptance_policy_fixture_observations(),
      "fixture.artifact.branch_comparison_report.v1" =>
        branch_comparison_report_fixture_observations(),
      "fixture.artifact.scheduler_handoff_manifest.v2" =>
        scheduler_handoff_manifest_fixture_observations(),
      "fixture.artifact.scheduler_handoff_manifest.resource_pressure_v1" =>
        scheduler_handoff_resource_pressure_fixture_observations(),
      "fixture.artifact.scheduler_handoff_manifest.resource_projection_battery_handoff_v1" =>
        scheduler_handoff_resource_projection_battery_handoff_fixture_observations(),
      "fixture.artifact.campaign_plan.leo_constellation_v1" =>
        campaign_plan_fixture_observations(),
      "fixture.artifact.campaign_repair.leo_constellation_v2" =>
        campaign_repair_fixture_observations(),
      "fixture.artifact.campaign_request_lint.v1" => campaign_request_lint_fixture_observations(),
      "fixture.artifact.campaign_strategy.leo_constellation_v3" =>
        campaign_strategy_fixture_observations(),
      "fixture.artifact.event_comparison.v1" =>
        Evidence.artifact_observations("event_comparison.v1", leo["event_comparisons"]["access"]),
      "fixture.artifact.reference_trajectory_comparison.v1" =>
        Evidence.artifact_observations("reference_trajectory_comparison.v1", envelope),
      "fixture.artifact.reference_trajectory_comparison.v2" =>
        Evidence.artifact_observations("reference_trajectory_comparison.v2", trajectory_report),
      "fixture.artifact.model_fidelity_declaration.v1" =>
        Evidence.artifact_observations(
          "model_fidelity_declaration.v1",
          Orbital.MissionAnalysis.Resource.Battery.fidelity_declaration()
        ),
      "fixture.artifact.component_fidelity_report.v1" =>
        Evidence.artifact_observations("component_fidelity_report.v1", compilation.fidelity),
      "fixture.artifact.spacecraft_mass_budget.v1" =>
        Evidence.artifact_observations("spacecraft_mass_budget.v1", compilation.mass_budget),
      "fixture.artifact.operating_conditions.v1" =>
        Evidence.artifact_observations(
          "operating_conditions.v1",
          Application.app_dir(:orbital_components, "priv/examples/spacecraft_conditions.json")
          |> File.read!()
          |> Orbital.Components.Catalog.decode!()
        ),
      "fixture.artifact.spacecraft_design.v2" =>
        Evidence.artifact_observations("spacecraft_design.v2", design),
      "fixture.artifact.spacecraft_design_compilation.v2" =>
        Evidence.artifact_observations("spacecraft_design_compilation.v2", compilation.evidence),
      "fixture.artifact.component_record.v1" =>
        Evidence.artifact_observations(
          "component_record.v1",
          Map.fetch!(catalog.records, {"example.battery", "1"})
        ),
      "fixture.artifact.component_binding.v1" =>
        Evidence.artifact_observations(
          "component_binding.v1",
          Map.fetch!(catalog.bindings, {"example.battery_binding", "1"})
        ),
      "fixture.artifact.avoidance_trade_report.v1" =>
        Evidence.artifact_observations("avoidance_trade_report.v1", avoidance),
      "fixture.artifact.conjunction_screening_report.v4" =>
        Evidence.artifact_observations("conjunction_screening_report.v4", screening),
      "fixture.artifact.model_validation_report.v1" =>
        Evidence.artifact_observations("model_validation_report.v1", model_report),
      "fixture.artifact.capability_catalog.v1" => capability_catalog_fixture_observations(),
      "fixture.artifact.candidate_activity.v2" => candidate_activity_fixture_observations(),
      "fixture.artifact.candidate_diff_report.v1" => candidate_diff_report_fixture_observations(),
      "fixture.artifact.candidate_diff_row.v1" => candidate_diff_row_fixture_observations(),
      "fixture.artifact.candidate_refresh.v2" => candidate_refresh_fixture_observations(),
      "fixture.artifact.candidate_refresh.candidate_rejection_replay" =>
        candidate_refresh_candidate_rejection_fixture_observations(),
      "fixture.artifact.candidate_refresh.candidate_scoped_quality_gate_selection_challenge" =>
        candidate_refresh_candidate_scoped_quality_gate_selection_challenge_fixture_observations(),
      "fixture.artifact.candidate_refresh.candidate_scoped_operational_readiness_selection_challenge" =>
        candidate_refresh_candidate_scoped_readiness_selection_challenge_fixture_observations(),
      "fixture.artifact.candidate_refresh.contact_contention_cross_station_replay" =>
        candidate_refresh_contact_contention_challenge_fixture_observations(),
      "fixture.artifact.candidate_refresh.contact_allocation_contradiction_replay" =>
        candidate_refresh_contact_allocation_contradiction_fixture_observations(),
      "fixture.artifact.candidate_refresh.contact_allocation_resource_selection_challenge" =>
        candidate_refresh_contact_allocation_resource_selection_challenge_fixture_observations(),
      "fixture.artifact.candidate_refresh.contact_filter_replay" =>
        candidate_refresh_contact_filter_fixture_observations(),
      "fixture.artifact.candidate_refresh.contact_intent_direction_replay" =>
        candidate_refresh_contact_intent_direction_fixture_observations(),
      "fixture.artifact.candidate_refresh.constraint_replay" =>
        candidate_refresh_constraint_fixture_observations(),
      "fixture.artifact.candidate_refresh.freshness_replay" =>
        candidate_refresh_freshness_fixture_observations(),
      "fixture.artifact.candidate_refresh.link_capacity_replay" =>
        candidate_refresh_link_capacity_fixture_observations(),
      "fixture.artifact.candidate_refresh.operational_readiness_replay" =>
        candidate_refresh_operational_readiness_fixture_observations(),
      "fixture.artifact.candidate_refresh.operational_readiness_selection_challenge" =>
        candidate_refresh_operational_readiness_selection_challenge_fixture_observations(),
      "fixture.artifact.candidate_refresh.timeline_activity_precondition_replay" =>
        candidate_refresh_timeline_activity_precondition_fixture_observations(),
      "fixture.artifact.candidate_refresh.timeline_activity_lifecycle_replay" =>
        candidate_refresh_timeline_activity_lifecycle_fixture_observations(),
      "fixture.artifact.candidate_refresh.timeline_lifecycle_state_replay" =>
        candidate_refresh_timeline_lifecycle_state_fixture_observations(),
      "fixture.artifact.candidate_refresh.resource_projection_replay" =>
        candidate_refresh_resource_projection_fixture_observations(),
      "fixture.artifact.candidate_refresh.timeline_transition_application_replay" =>
        candidate_refresh_timeline_transition_application_fixture_observations(),
      "fixture.artifact.candidate_refresh.objective_gap_replay" =>
        candidate_refresh_objective_gap_fixture_observations(),
      "fixture.artifact.candidate_refresh.quality_gate_replay" =>
        candidate_refresh_quality_gate_fixture_observations(),
      "fixture.artifact.candidate_refresh.quality_gate_unavailable_resource_selection_challenge" =>
        candidate_refresh_quality_gate_unavailable_resource_selection_challenge_fixture_observations(),
      "fixture.artifact.candidate_refresh.refresh_budget_replay" =>
        candidate_refresh_refresh_budget_fixture_observations(),
      "fixture.artifact.candidate_refresh.resource_filter_replay" =>
        candidate_refresh_resource_filter_fixture_observations(),
      "fixture.artifact.candidate_refresh.station_calendar_replay" =>
        candidate_refresh_station_calendar_fixture_observations(),
      "fixture.artifact.candidate_refresh.resource_provenance_v1" =>
        candidate_refresh_resource_provenance_fixture_observations(),
      "fixture.artifact.candidate_rejection_report.v2" =>
        candidate_rejection_report_fixture_observations(),
      "fixture.artifact.command_window_report.v2" => command_window_report_fixture_observations(),
      "fixture.artifact.constraint_report.v1" => constraint_report_fixture_observations(),
      "fixture.artifact.contact_allocation_report.reduced_capacity_pack" =>
        contact_allocation_capacity_pack_report_fixture_observations(),
      "fixture.artifact.contact_allocation_capacity_pack_summary.v2" =>
        contact_allocation_capacity_pack_summary_fixture_observations(),
      "fixture.artifact.contact_allocation_summary.v2" =>
        contact_allocation_summary_fixture_observations(),
      "fixture.artifact.contact_allocation_report.v2" =>
        contact_allocation_report_fixture_observations(),
      "fixture.artifact.contact_allocation_reservation_conflict_summary.v2" =>
        contact_allocation_reservation_conflict_summary_fixture_observations(),
      "fixture.artifact.contact_allocation_station_pressure_summary.v2" =>
        contact_allocation_station_pressure_summary_fixture_observations(),
      "fixture.artifact.contact_allocation_provider_reservation_request_summary.v2" =>
        contact_allocation_provider_reservation_request_summary_fixture_observations(),
      "fixture.artifact.contact_contention_report.v2" =>
        contact_contention_report_fixture_observations(),
      "fixture.artifact.contact_contention_report.cross_station_spacecraft" =>
        contact_contention_cross_station_fixture_observations(),
      "fixture.artifact.contact_contention_resolution_report.v2" =>
        contact_contention_resolution_report_fixture_observations(),
      "fixture.artifact.contact_contention_resolution_summary.v2" =>
        contact_contention_resolution_summary_fixture_observations(),
      "fixture.artifact.contact_filter_report.v2" => contact_filter_report_fixture_observations(),
      "fixture.artifact.contact_intent.v2" => contact_intent_fixture_observations(),
      "fixture.artifact.contact_intent_summary.v2" =>
        contact_intent_summary_fixture_observations(),
      "fixture.artifact.environment_model_capability.constant_earth_rotation" =>
        environment_model_capability_constant_earth_rotation_fixture_observations(),
      "fixture.artifact.environment_model_capability.analytic_sun" =>
        environment_model_capability_analytic_sun_fixture_observations(),
      "fixture.artifact.environment_provider_capability.constant_earth_rotation" =>
        environment_provider_capability_constant_earth_rotation_fixture_observations(),
      "fixture.artifact.environment_provider_capability.exponential_atmosphere" =>
        environment_provider_capability_exponential_atmosphere_fixture_observations(),
      "fixture.artifact.environment_provider_capability.analytic_sun" =>
        environment_provider_capability_analytic_sun_fixture_observations(),
      "fixture.artifact.environment_provider_capability.tabular_earth_orientation" =>
        environment_provider_capability_tabular_earth_orientation_fixture_observations(),
      "fixture.artifact.execution_report.v1" => execution_report_fixture_observations(),
      "fixture.artifact.freshness_report.v1" => freshness_report_fixture_observations(),
      "fixture.artifact.invalidated_candidate.v1" => invalidated_candidate_fixture_observations(),
      "fixture.artifact.link_capacity_report.v2" => link_capacity_report_fixture_observations(),
      "fixture.artifact.link_capacity_summary.v2" => link_capacity_summary_fixture_observations(),
      "fixture.artifact.relay_data_path_summary.v1" =>
        relay_data_path_summary_fixture_observations(),
      "fixture.artifact.maneuver_execution_delta.v1" =>
        maneuver_execution_delta_fixture_observations(),
      "fixture.artifact.maneuver_review_report.v2" =>
        maneuver_review_report_fixture_observations(),
      "fixture.artifact.maneuver_recommendation.v1" =>
        maneuver_recommendation_fixture_observations(),
      "fixture.artifact.manifest_field_reference.v1" =>
        manifest_field_reference_fixture_observations(),
      "fixture.artifact.model_acceptance_report.operational_import" =>
        model_acceptance_report_fixture_observations(),
      "fixture.artifact.monte_carlo_reproducibility_report.v1" =>
        monte_carlo_reproducibility_report_fixture_observations(),
      "fixture.artifact.objective_satisfaction_report.v1" =>
        objective_satisfaction_report_fixture_observations(),
      "fixture.artifact.objective_tradeoff_report.v1" =>
        objective_tradeoff_report_fixture_observations(),
      "fixture.artifact.ranking_comparison_report.v1" =>
        ranking_comparison_report_fixture_observations(),
      "fixture.artifact.tracking_input.v1" =>
        Evidence.artifact_observations(
          "tracking_input.v1",
          JSON.decode!(File.read!("study_results/tracking_reference.json"))
        ),
      "fixture.artifact.realized_activity.v2" => realized_activity_fixture_observations(),
      "fixture.artifact.realized_state_snapshot.v3" =>
        realized_state_snapshot_fixture_observations(),
      "fixture.artifact.refresh_budget_report.v1" => refresh_budget_report_fixture_observations(),
      "fixture.artifact.refreshed_window.v1" => refreshed_window_fixture_observations(),
      "fixture.artifact.remaining_horizon.v1" => remaining_horizon_fixture_observations(),
      "fixture.artifact.pareto_frontier_report.v1" =>
        pareto_frontier_report_fixture_observations(),
      "fixture.artifact.plan_delta.v2" => plan_delta_fixture_observations(),
      "fixture.artifact.planned_activity.v2" => planned_activity_fixture_observations(),
      "fixture.artifact.policy_bundle.command_contact_authority" =>
        command_contact_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.conservative_ops" =>
        conservative_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.contact_command_review" =>
        contact_command_review_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.default" => default_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.degraded_payload_guard" =>
        degraded_payload_guard_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.ground_network_allocation" =>
        ground_network_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.maneuver_authority" =>
        maneuver_authority_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.operator_review_queue_authority" =>
        operator_review_queue_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.organization_adapter" =>
        organization_adapter_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.resource_projection_authority" =>
        resource_projection_authority_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.timeline_protection" =>
        timeline_protection_policy_bundle_fixture_observations(),
      "fixture.artifact.policy_bundle.v2" => policy_bundle_fixture_observations(),
      "fixture.artifact.policy_decision.v2" => policy_decision_fixture_observations(),
      "fixture.artifact.proposed_contact.v2" => proposed_contact_fixture_observations(),
      "fixture.artifact.validation_safety_case_summary.v2" =>
        validation_safety_case_summary_fixture_observations(),
      "fixture.artifact.operator_review_package.v2" =>
        operator_review_package_fixture_observations(),
      "fixture.artifact.operator_review_package.resource_pressure_v1" =>
        operator_review_resource_pressure_fixture_observations(),
      "fixture.artifact.operator_review_package.resource_projection_battery_handoff_v1" =>
        operator_review_resource_projection_battery_handoff_fixture_observations(),
      "fixture.artifact.operational_execution_boundary_summary.v2" =>
        operational_execution_boundary_summary_fixture_observations(),
      "fixture.artifact.operational_import_eligibility_summary.v2" =>
        operational_import_eligibility_summary_fixture_observations(),
      "fixture.artifact.operational_readiness_report.v2" =>
        operational_readiness_report_fixture_observations(),
      "fixture.artifact.operational_readiness_report.resource_pressure_v1" =>
        operational_readiness_resource_pressure_fixture_observations(),
      "fixture.artifact.operational_readiness_gate_summary.v2" =>
        operational_readiness_gate_summary_fixture_observations(),
      "fixture.artifact.operational_quality_gate_summary.v2" =>
        operational_quality_gate_summary_fixture_observations(),
      "fixture.artifact.operational_quality_gate_import_readiness_summary.v2" =>
        operational_quality_gate_import_readiness_summary_fixture_observations(),
      "fixture.artifact.operational_quality_gate_unavailable_resource_summary.v2" =>
        operational_quality_gate_unavailable_resource_summary_fixture_observations(),
      "fixture.artifact.operational_quality_gate_unavailable_resource_summary.resource_projection_v1" =>
        operational_quality_gate_unavailable_resource_summary_checked_in_observations(),
      "fixture.artifact.operational_quality_gate_operator_training_summary.v2" =>
        operational_quality_gate_operator_training_summary_fixture_observations(),
      "fixture.artifact.operational_quality_gate_schema_validation_summary.v2" =>
        operational_quality_gate_schema_validation_summary_fixture_observations(),
      "fixture.artifact.operational_timeline_report.v2" =>
        operational_timeline_report_fixture_observations(),
      "fixture.artifact.optimizer_contract.v1" => optimizer_contract_fixture_observations(),
      "fixture.artifact.provider_counteroffer_import_readiness_summary.v1" =>
        provider_counteroffer_import_readiness_summary_fixture_observations(),
      "fixture.artifact.provider_counteroffer_plan_impact_summary.v1" =>
        provider_counteroffer_plan_impact_summary_fixture_observations(),
      "fixture.artifact.provider_counteroffer_report.v2" =>
        provider_counteroffer_report_fixture_observations(),
      "fixture.artifact.provider_counteroffer_review_summary.v1" =>
        provider_counteroffer_review_summary_fixture_observations(),
      "fixture.artifact.quality_gate_report.v2" => quality_gate_report_fixture_observations(),
      "fixture.artifact.quality_gate_report.resource_pressure_v1" =>
        quality_gate_resource_pressure_fixture_observations(),
      "fixture.artifact.resource_filter_report.v2" =>
        resource_filter_report_fixture_observations(),
      "fixture.artifact.resource_filter_summary.v2" =>
        resource_filter_summary_fixture_observations(),
      "fixture.artifact.resource_filter_report.stale_resource_summary_margins" =>
        resource_filter_stale_margin_fixture_observations(),
      "fixture.artifact.resource_projection_report.v2" =>
        resource_projection_report_fixture_observations(),
      "fixture.artifact.resource_projection_flow_summary.v2" =>
        resource_projection_flow_summary_fixture_observations(),
      "fixture.artifact.resource_projection_report.battery_handoff_v1" =>
        resource_projection_battery_handoff_fixture_observations(),
      "fixture.artifact.resource_projection_report.stale_resource_summary_margins" =>
        resource_projection_stale_margin_fixture_observations(),
      "fixture.artifact.resource_summary.v1" => resource_summary_fixture_observations(),
      "fixture.artifact.result_artifact.candidate_refresh_v1" =>
        candidate_refresh_result_artifact_fixture_observations(),
      "fixture.artifact.result_artifact.candidate_refresh_orbit_data_v1" =>
        candidate_refresh_orbit_data_result_artifact_fixture_observations(),
      "fixture.artifact.result_artifact.ground_track_crossings" =>
        ground_track_result_artifact_fixture_observations(),
      "fixture.artifact.result_artifact.leo_access_demo" =>
        leo_access_result_artifact_fixture_observations(),
      "fixture.artifact.result_artifact.leo_access_demo_manifest" =>
        leo_access_manifest_result_artifact_fixture_observations(),
      "fixture.artifact.result_artifact.leo_constellation_campaign" =>
        result_artifact_fixture_observations(),
      "fixture.artifact.result_artifact.leo_dispersion_monte_carlo" =>
        monte_carlo_result_artifact_fixture_observations(),
      "fixture.artifact.result_artifact.mission_plan_checkout" =>
        mission_plan_checkout_result_artifact_fixture_observations(),
      "fixture.artifact.result_artifact.raise_apogee_search" =>
        raise_apogee_result_artifact_fixture_observations(),
      "fixture.artifact.score_term_report.v1" => score_term_report_fixture_observations(),
      "fixture.artifact.schema_validation_batch_report.v1" =>
        schema_validation_batch_report_fixture_observations(),
      "fixture.artifact.schema_validation_report.v1" =>
        schema_validation_report_fixture_observations(),
      "fixture.artifact.schema_migration_report.deprecated_campaign_plan" =>
        schema_migration_report_fixture_observations(),
      "fixture.artifact.schema_migration_report.future_campaign_plan" =>
        schema_migration_future_contract_fixture_observations(),
      "fixture.artifact.source_window_lineage.v1" => source_window_lineage_fixture_observations(),
      "fixture.artifact.spacecraft_state_estimate.v1" =>
        spacecraft_state_estimate_fixture_observations(),
      "fixture.artifact.station_calendar_precedence_summary.v2" =>
        station_calendar_precedence_summary_fixture_observations(),
      "fixture.artifact.station_calendar_provider.v1" =>
        station_calendar_provider_fixture_observations(),
      "fixture.artifact.station_calendar_report.stale_provider_reservation_hold" =>
        station_calendar_report_fixture_observations(),
      "fixture.artifact.station_reservation_review_summary.v2" =>
        station_reservation_review_summary_fixture_observations(),
      "fixture.artifact.station_reservation_hold_summary.v2" =>
        station_reservation_hold_summary_fixture_observations(),
      "fixture.artifact.station_reservation_hold_import_readiness_summary.v2" =>
        station_reservation_hold_import_readiness_summary_fixture_observations(),
      "fixture.artifact.station_reservation_report.stale_provider_reservation_hold" =>
        station_reservation_report_fixture_observations(),
      "fixture.artifact.station_calendar_report.v2" =>
        checked_in_station_calendar_report_fixture_observations(),
      "fixture.artifact.strategy_branch.v2" => strategy_branch_fixture_observations(),
      "fixture.artifact.strategy_recommendation.v2" =>
        strategy_recommendation_fixture_observations(),
      "fixture.artifact.study_benchmark.distributed_concurrency_sweep" =>
        distributed_concurrency_benchmark_fixture_observations(),
      "fixture.artifact.study_benchmark.distributed_chunk_sweep" =>
        distributed_chunk_benchmark_fixture_observations(),
      "fixture.artifact.study_benchmark.distributed_diagnostic_sweep" =>
        distributed_diagnostic_benchmark_fixture_observations(),
      "fixture.artifact.study_benchmark.distributed_monte_carlo_chunked" =>
        distributed_monte_carlo_chunked_benchmark_fixture_observations(),
      "fixture.artifact.study_benchmark.distributed_monte_carlo_scaling" =>
        distributed_monte_carlo_scaling_benchmark_fixture_observations(),
      "fixture.artifact.study_benchmark.monte_carlo_scaling" =>
        monte_carlo_scaling_benchmark_fixture_observations(),
      "fixture.artifact.study_benchmark.nx_study_benchmark" =>
        nx_study_benchmark_fixture_observations(),
      "fixture.artifact.study_benchmark.v1" => study_benchmark_fixture_observations(),
      "fixture.artifact.study_manifest_lint.v1" => study_manifest_lint_fixture_observations(),
      "fixture.artifact.subsystem_model_capability.battery" =>
        subsystem_model_capability_fixture_observations(),
      "fixture.artifact.subsystem_model_capability.storage" =>
        subsystem_model_capability_storage_fixture_observations(),
      "fixture.artifact.timeline_activity_approval_state.v1" =>
        timeline_activity_approval_state_fixture_observations(),
      "fixture.artifact.timeline_activity_lifecycle_state.v2" =>
        timeline_activity_lifecycle_state_fixture_observations(),
      "fixture.artifact.timeline_activity_precondition_summary.v1" =>
        timeline_activity_precondition_summary_fixture_observations(),
      "fixture.artifact.timeline_activity_state.v2" =>
        timeline_activity_state_fixture_observations(),
      "fixture.artifact.timeline_activity_status_state.v1" =>
        timeline_activity_status_state_fixture_observations(),
      "fixture.artifact.timeline_dependency_impact_summary.v2" =>
        timeline_dependency_impact_summary_fixture_observations(),
      "fixture.artifact.timeline_diff_report.v2" => timeline_diff_report_fixture_observations(),
      "fixture.artifact.timeline_diff_summary.v1" => timeline_diff_summary_fixture_observations(),
      "fixture.artifact.timeline_feedback_report.v2" =>
        timeline_feedback_report_fixture_observations(),
      "fixture.artifact.timeline_integrity_report.v2" =>
        timeline_integrity_report_fixture_observations(),
      "fixture.artifact.timeline_lifecycle_state_summary.v1" =>
        timeline_lifecycle_state_summary_fixture_observations(),
      "fixture.artifact.timeline_preservation_report.v1" =>
        timeline_preservation_report_fixture_observations(),
      "fixture.artifact.timeline_preservation_status.v1" =>
        timeline_preservation_status_fixture_observations(),
      "fixture.artifact.timeline_publication_summary.v2" =>
        timeline_publication_summary_fixture_observations(),
      "fixture.artifact.timeline_transition_application_report.v2" =>
        timeline_transition_application_report_fixture_observations(),
      "fixture.artifact.timeline_transition_application_selected_integrity.v1" =>
        timeline_transition_application_selected_integrity_fixture_observations(),
      "fixture.artifact.timeline_transition_application_selected_integrity_summary.v1" =>
        timeline_transition_application_selected_integrity_summary_fixture_observations(),
      "fixture.artifact.timeline_transition_application_summary.v2" =>
        timeline_transition_application_summary_fixture_observations(),
      "fixture.artifact.validation_check.v1" => validation_check_fixture_observations(),
      "fixture.artifact.validation_record.v1" => validation_record_fixture_observations(),
      "fixture.artifact.validation_reference_report.v1" =>
        validation_reference_report_fixture_observations(),
      "fixture.artifact.validation_tolerance_policy.v1" =>
        validation_tolerance_policy_fixture_observations(),
      "fixture.force_model.atmospheric_drag.earth_400km" =>
        atmospheric_drag_fixture_observations(),
      "fixture.j2.circular_leo_600s" => j2_fixture_observations(),
      "fixture.propagator.j2_drag.earth_400km_24h_step_convergence" =>
        j2_drag_convergence_fixture_observations(),
      "fixture.propagator.two_body_drag.earth_400km_600s" => two_body_drag_fixture_observations(),
      "fixture.two_body.circular_leo_600s" => two_body_fixture_observations(),
      "fixture.artifact.authority_context.v1" => authority_context_fixture_observations(),
      "fixture.artifact.campaign_plan_search_trace.v1" =>
        campaign_plan_search_trace_fixture_observations(),
      "fixture.artifact.candidate_refresh_execution.v2" =>
        candidate_refresh_execution_fixture_observations(),
      "fixture.artifact.station_keeping_plan.v1" =>
        Evidence.artifact_observations("station_keeping_plan.v1", station_keeping_plan()),
      "fixture.artifact.delta_v_budget.v1" =>
        Evidence.artifact_observations("delta_v_budget.v1", propulsion_budget()),
      "fixture.artifact.maneuver_design_plan.v1" =>
        Evidence.artifact_observations("maneuver_design_plan.v1", maneuver_plan()),
      "fixture.artifact.od_solution.v1" =>
        Evidence.artifact_observations("od_solution.v1", od.solution),
      "fixture.artifact.od_residuals.v1" =>
        Evidence.artifact_observations("od_residuals.v1", od.residuals),
      "fixture.artifact.od_filter_history.v1" =>
        Evidence.artifact_observations("od_filter_history.v1", od.history),
      "fixture.artifact.data_budget.v1" => recorder_budget_observations(),
      "fixture.artifact.downlink_pass_capacity.v1" => pass_capacity_observations(),
      "fixture.artifact.downlink_link_budget.v1" => downlink_link_budget_fixture_observations(),
      "fixture.artifact.local_search_optimization_certificate.v1" =>
        local_search_optimization_certificate_fixture_observations(),
      "fixture.artifact.resource_state_trace.v1" => resource_state_trace_fixture_observations(),
      "fixture.artifact.study_checkpoint.v2" => study_checkpoint_fixture_observations(),
      "fixture.artifact.timeline_revision.v1" => timeline_revision_fixture_observations()
    })
  end

  defp propulsion_budget do
    system = propulsion_system()

    {:ok, report} =
      Orbital.ManeuverDesign.Budget.evaluate(system, [
        %{
          "mode" => "bol",
          "category" => "attitude",
          "phase" => "operations",
          "source" => "Reference mass allocation",
          "propellant_kg" => 1
        }
      ])

    report
  end

  defp propulsion_system do
    path =
      Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_design.json")

    design = path |> File.read!() |> JSON.decode!()

    conditions =
      Application.app_dir(
        :orbital_components,
        "priv/examples/propulsion_spacecraft_conditions.json"
      )
      |> File.read!()
      |> JSON.decode!()

    {:ok, compiled} =
      Orbital.Propulsion.compile(design, Orbital.Components.Catalog.load!())

    {:ok, %{system: system}} = Orbital.Propulsion.instantiate(compiled, conditions)
    system
  end

  defp station_keeping_plan do
    alias Orbital.ManeuverDesign.{Problem, StationKeeping}
    alias Orbital.Astro.{Scenario, Propagators.Numerical}
    alias Orbital.Foundation.{CentralBody, StateVector, Epoch, Frame}
    system = propulsion_system()
    radius = 7000.0
    speed = :math.sqrt(CentralBody.earth().mu_km3_s2 / radius)

    s =
      StateVector.new!({radius, 0, 0}, {0, speed, 0}, Epoch.new!(0), Frame.earth_inertial_j2000())

    scenario =
      Scenario.new!(:coast, Orbital.Propulsion.spacecraft(system), s,
        duration_s: 86400,
        output_step_s: 600
      )

    base = Problem.new(scenario, [{Numerical.Gravity, []}], {Numerical.DOP853, []})

    {:ok, result} =
      StationKeeping.run(base, system, "bol", {StationKeeping.Altitude, %{band_km: {6999, 7001}}})

    result.plan
  end

  defp maneuver_plan do
    alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector}
    alias Orbital.Astro.{Scenario, Propagators.Numerical}
    alias Orbital.ManeuverDesign.{Designs, Problem}
    mu = CentralBody.earth().mu_km3_s2

    state =
      StateVector.new!(
        {7000, 0, 0},
        {0, :math.sqrt(mu / 7000), 0},
        Epoch.new!(0),
        Frame.earth_inertial_j2000()
      )

    scenario =
      Scenario.new!(:transfer, Spacecraft.new!(:sc, 100), state,
        duration_s: 5000,
        output_step_s: 100
      )

    base = %Problem{
      scenario: scenario,
      mu: mu,
      forces: [{Numerical.Gravity, []}],
      integrator: {Numerical.DOP853, [max_step_s: 30]},
      controls: [],
      goals: []
    }

    {:ok, problem} = Designs.raising(base, 7100, averaged: false)
    {:ok, result} = Orbital.ManeuverDesign.solve(problem)
    result.plan
  end

  defp od_products do
    alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector}
    alias Orbital.Estimation.{Filter, GNSS}
    alias Orbital.Foundation.Matrix
    alias Orbital.Astro.{Scenario, Propagators.Numerical.Gravity}

    st =
      StateVector.new!(
        {7000, 0, 0},
        {0, 7.5, 0},
        Epoch.new!(0, :utc),
        Frame.earth_inertial_j2000()
      )

    s = Scenario.new!(:fit, Spacecraft.new!(:sc, 10), st, duration_s: 60, output_step_s: 60)
    z = GNSS.position(st.epoch, st.frame, st.position_km, GNSS.noise(0.01))
    {:ok, r} = Filter.run(s, [{Gravity, []}], [z], covariance: Matrix.identity(6))
    {:ok, products} = Orbital.Estimation.Evidence.build(r, history: true)
    products
  end

  defp recorder_budget_observations do
    alias Orbital.MissionReference.{Attitude.Reference, ReferenceMission, Resource.DataBudget}
    dir = Application.app_dir(:orbital_mission_reference, "priv/studies")
    study = ReferenceMission.load!(Path.join(dir, "illumination_recorder.json"))
    mission = ReferenceMission.load!(Path.join(dir, study["mission_manifest"]))
    budget = DataBudget.build(study, Reference.run!(mission, study))
    Evidence.artifact_observations("data_budget.v1", budget)
  end

  defp pass_capacity_observations do
    alias Orbital.Link.{PassCapacity, PassExample}
    prepared = PassCapacity.prepare(PassExample.declaration(), PassExample.policy())

    capacity =
      PassCapacity.build(
        PassExample.contact(),
        prepared,
        fn t -> PassExample.geometry(100, t / 20) end,
        PassExample.source(),
        PassExample.controls()
      )

    Evidence.artifact_observations("downlink_pass_capacity.v1", capacity)
  end
end
