defmodule OrbitalDynamics.FacadeCompat do
  @moduledoc """
  TEMPORARY test-only shim (G4a): the facade functions removed from `OrbitalDynamics`, with their
  original bodies, so the tests that called them keep compiling and passing. G4b1/2/3 retarget
  every caller to the real package API (see `refactor/analysis/G4a_facade_removed.exs` and
  `G4a_facade_removed_nondirect.exs`) and then delete this module.
  """

  alias Orbital.Activity
  alias Orbital.Activity.TemplateCatalog, as: ActivityTemplateCatalog
  alias Orbital.Astro.Environment
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.FrameTransform
  alias Orbital.Astro.Propagators.J2Drag
  alias Orbital.Astro.Propagators.TwoBody
  alias Orbital.Astro.ScenarioRunner
  alias Orbital.Contacts.ContactPlanning.CommandWindow
  alias Orbital.Contacts.ContactPlanning.ContactAllocation
  alias Orbital.Contacts.ContactPlanning.ContactContention
  alias Orbital.Contacts.ContactPlanning.ContactIntent
  alias Orbital.Contacts.ContactPlanning.LinkCapacity
  alias Orbital.Contacts.GroundNetwork.ContactFilter
  alias Orbital.Contacts.GroundNetwork.StationCalendar
  alias Orbital.Events.EventDetectors.AccessWindows
  alias Orbital.Events.EventDetectors.Eclipses
  alias Orbital.Events.EventDetectors.GroundTrackCrossings
  alias Orbital.Events.EventDetectors.TargetVisibility
  alias Orbital.Foundation.OrbitElements
  alias Orbital.Foundation.Units
  alias Orbital.Governance.ManeuverReview
  alias Orbital.Governance.Policy
  alias Orbital.Link.DownlinkLinkBudget
  alias Orbital.Optimization.Comparison
  alias Orbital.Optimization.LocalSearch
  alias Orbital.Optimization.LocalSearchCertificate
  alias Orbital.OrbitData
  alias Orbital.Resources.ResourceFilter
  alias Orbital.Resources.ResourceProjection
  alias Orbital.Resources.ResourceStateTrace
  alias Orbital.Resources.ResourceSummary
  alias Orbital.Resources.SubsystemModel
  alias Orbital.Studies.MissionPlan
  alias Orbital.Studies.Runner, as: StudyRunner
  alias Orbital.Studies.Study
  alias Orbital.Timeline
  alias Orbital.Timeline.Feedback, as: TimelineFeedback
  alias OrbitalDynamics.Benchmark.Study.Report, as: StudyBenchmarkReport
  alias OrbitalDynamics.CampaignPlanner
  alias OrbitalDynamics.CandidateRefresh
  alias OrbitalDynamics.Constraints.ArtifactMetric
  alias OrbitalDynamics.Constraints.CampaignLocal
  alias OrbitalDynamics.HandoffManifest
  alias OrbitalDynamics.OperationalReadiness
  alias OrbitalDynamics.OperationalScale
  alias OrbitalDynamics.OperatorReview
  alias OrbitalDynamics.Replanning
  alias OrbitalDynamics.TimelineFeedbackReport
  alias OrbitalDynamics.Validation

  def propagate(scenario, opts \\ []) do
    TwoBody.propagate(scenario, opts)
  end

  def propagate_j2_drag(scenario, opts \\ []) do
    J2Drag.propagate(scenario, opts)
  end

  def analyze(scenarios, opts \\ []) do
    ScenarioRunner.run(scenarios, opts)
  end

  def analyze_study(%Study{} = study, opts \\ []) do
    runner_opts =
      [
        propagator: study.propagator,
        propagator_opts: study.propagator_opts
      ]
      |> Keyword.merge(opts)

    ScenarioRunner.run(study.scenarios, runner_opts)
  end

  def task_chunking_recommendation(scenarios_or_count, opts \\ []) do
    ScenarioRunner.task_chunking_recommendation(scenarios_or_count, opts)
  end

  def resolve_task_chunk_size(scenarios_or_count, opts \\ []) do
    ScenarioRunner.resolve_task_chunk_size(scenarios_or_count, opts)
  end

  def validate_study_run_inputs(%Study{} = study, opts \\ []) do
    StudyRunner.validate_run_inputs(study, opts)
  end

  def candidate_refresh(result_set, opts \\ []) do
    CandidateRefresh.build(result_set, opts)
  end

  def candidate_refresh_source_report_summary(refresh_or_artifact) do
    CandidateRefresh.source_report_summary(refresh_or_artifact)
  end

  def candidate_refresh_operational_readiness_replay_summary(refresh_or_artifact) do
    CandidateRefresh.operational_readiness_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_quality_gate_replay_summary(refresh_or_artifact) do
    CandidateRefresh.quality_gate_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_model_acceptance_replay_summary(refresh_or_artifact) do
    CandidateRefresh.model_acceptance_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_validation_safety_case_replay_summary(refresh_or_artifact) do
    CandidateRefresh.validation_safety_case_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_freshness_replay_summary(refresh_or_artifact) do
    CandidateRefresh.freshness_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_refresh_budget_replay_summary(refresh_or_artifact) do
    CandidateRefresh.refresh_budget_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_schema_validation_replay_summary(refresh_or_artifact) do
    CandidateRefresh.schema_validation_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_candidate_diff_replay_summary(refresh_or_artifact) do
    CandidateRefresh.candidate_diff_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_candidate_rejection_replay_summary(refresh_or_artifact) do
    CandidateRefresh.candidate_rejection_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_provider_counteroffer_replay_summary(refresh_or_artifact) do
    CandidateRefresh.provider_counteroffer_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_contact_contention_replay_summary(refresh_or_artifact) do
    CandidateRefresh.contact_contention_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_contact_contention_resolution_replay_summary(refresh_or_artifact) do
    CandidateRefresh.contact_contention_resolution_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_contact_allocation_replay_summary(refresh_or_artifact) do
    CandidateRefresh.contact_allocation_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_link_capacity_replay_summary(refresh_or_artifact) do
    CandidateRefresh.link_capacity_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_contact_filter_replay_summary(refresh_or_artifact) do
    CandidateRefresh.contact_filter_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_resource_filter_replay_summary(refresh_or_artifact) do
    CandidateRefresh.resource_filter_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_resource_projection_replay_summary(refresh_or_artifact) do
    CandidateRefresh.resource_projection_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_storage_downlink_pressure_replay_summary(refresh_or_artifact) do
    CandidateRefresh.storage_downlink_pressure_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_station_calendar_replay_summary(refresh_or_artifact) do
    CandidateRefresh.station_calendar_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_station_reservation_replay_summary(refresh_or_artifact) do
    CandidateRefresh.station_reservation_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_command_window_replay_summary(refresh_or_artifact) do
    CandidateRefresh.command_window_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_maneuver_review_replay_summary(refresh_or_artifact) do
    CandidateRefresh.maneuver_review_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_contact_intent_replay_summary(refresh_or_artifact) do
    CandidateRefresh.contact_intent_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_diff_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_diff_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_integrity_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_integrity_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_activity_state_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_activity_state_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_activity_status_state_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_activity_status_state_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_activity_approval_state_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_activity_approval_state_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_activity_lifecycle_state_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_activity_lifecycle_state_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_activity_precondition_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_activity_precondition_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_preservation_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_preservation_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_lifecycle_state_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_lifecycle_state_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_dependency_impact_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_dependency_impact_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_publication_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_publication_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_transition_application_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_transition_application_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_objective_gap_replay_summary(refresh_or_artifact) do
    CandidateRefresh.objective_gap_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_constraint_replay_summary(refresh_or_artifact) do
    CandidateRefresh.constraint_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_timeline_feedback_replay_summary(refresh_or_artifact) do
    CandidateRefresh.timeline_feedback_replay_summary(refresh_or_artifact)
  end

  def candidate_refresh_operational_timeline_replay_summary(refresh_or_artifact) do
    CandidateRefresh.operational_timeline_replay_summary(refresh_or_artifact)
  end

  def campaign_plan(result_set, opts \\ []) do
    CampaignPlanner.build(result_set, opts)
  end

  def campaign_plan_with_local_search(result_set, opts) do
    CampaignPlanner.build_with_local_search(result_set, opts)
  end

  def campaign_repair(request) do
    Replanning.repair(request)
  end

  def campaign_strategy(request) do
    Replanning.strategy(request)
  end

  def campaign_repair_from_file!(path, opts \\ []) do
    Replanning.repair_from_file!(path, opts)
  end

  def campaign_strategy_from_file!(path, opts \\ []) do
    Replanning.strategy_from_file!(path, opts)
  end

  def campaign_request_validation_report(type, path, opts \\ []) do
    Replanning.request_validation_report(type, path, opts)
  end

  def mission_plan_activity_from_map!(activity) do
    Activity.from_map!(activity)
  end

  def mission_plan_activity_from_map(activity) do
    mission_plan_activity_from_map!(activity)
  end

  def mission_plan_activity_to_artifact_map(activity) do
    Activity.to_artifact_map(activity)
  end

  def mission_plan_activity_put_status!(activity, status) do
    activity
    |> Activity.from_map!()
    |> Activity.put_status!(status)
  end

  def mission_plan_activity_put_status(activity, status) do
    mission_plan_activity_put_status!(activity, status)
  end

  def mission_plan_activity_status_transition(activity, status) do
    activity
    |> Activity.from_map!()
    |> Activity.status_transition(status)
  end

  def mission_plan_activity_transition_status!(activity, status) do
    activity
    |> Activity.from_map!()
    |> Activity.transition_status!(status)
  end

  def mission_plan_activity_transition_status(activity, status) do
    mission_plan_activity_transition_status!(activity, status)
  end

  def mission_plan_activity_precondition_summary(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.precondition_summary()
  end

  def mission_plan_activity_put_approval_status!(activity, approval_status) do
    activity
    |> Activity.from_map!()
    |> Activity.put_approval_status!(approval_status)
  end

  def mission_plan_activity_put_approval_status(activity, approval_status) do
    mission_plan_activity_put_approval_status!(activity, approval_status)
  end

  def mission_plan_activity_approval_transition(activity, approval_status) do
    activity
    |> Activity.from_map!()
    |> Activity.approval_transition(approval_status)
  end

  def mission_plan_activity_transition_approval_status!(activity, approval_status) do
    activity
    |> Activity.from_map!()
    |> Activity.transition_approval_status!(approval_status)
  end

  def mission_plan_activity_transition_approval_status(activity, approval_status) do
    mission_plan_activity_transition_approval_status!(activity, approval_status)
  end

  def mission_plan_activity_apply_lifecycle_event!(activity, event) do
    activity
    |> Activity.from_map!()
    |> Activity.apply_lifecycle_event!(event)
  end

  def mission_plan_activity_apply_lifecycle_event(activity, event) do
    mission_plan_activity_apply_lifecycle_event!(activity, event)
  end

  def mission_plan_activity_approve!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.approve!()
  end

  def mission_plan_activity_approve(activity) do
    mission_plan_activity_approve!(activity)
  end

  def mission_plan_activity_reject!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.reject!()
  end

  def mission_plan_activity_reject(activity) do
    mission_plan_activity_reject!(activity)
  end

  def mission_plan_activity_lock!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.lock!()
  end

  def mission_plan_activity_lock(activity) do
    mission_plan_activity_lock!(activity)
  end

  def mission_plan_activity_start_execution!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.start_execution!()
  end

  def mission_plan_activity_start_execution(activity) do
    mission_plan_activity_start_execution!(activity)
  end

  def mission_plan_activity_record_execution!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.record_execution!()
  end

  def mission_plan_activity_record_execution(activity) do
    mission_plan_activity_record_execution!(activity)
  end

  def mission_plan_activity_record_completion!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.record_completion!()
  end

  def mission_plan_activity_record_completion(activity) do
    mission_plan_activity_record_completion!(activity)
  end

  def mission_plan_activity_record_partial!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.record_partial!()
  end

  def mission_plan_activity_record_partial(activity) do
    mission_plan_activity_record_partial!(activity)
  end

  def mission_plan_activity_record_failure!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.record_failure!()
  end

  def mission_plan_activity_record_failure(activity) do
    mission_plan_activity_record_failure!(activity)
  end

  def mission_plan_activity_record_miss!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.record_miss!()
  end

  def mission_plan_activity_record_miss(activity) do
    mission_plan_activity_record_miss!(activity)
  end

  def mission_plan_activity_delay!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.delay!()
  end

  def mission_plan_activity_delay(activity) do
    mission_plan_activity_delay!(activity)
  end

  def mission_plan_activity_cancel!(activity) do
    activity
    |> Activity.from_map!()
    |> Activity.cancel!()
  end

  def mission_plan_activity_cancel(activity) do
    mission_plan_activity_cancel!(activity)
  end

  def policy_bundles do
    Policy.bundles()
  end

  def policy_bundle!(id) do
    Policy.bundle!(id)
  end

  def policy_bundle_artifact!(id) do
    Policy.bundle_artifact!(id)
  end

  def policy_bundle_artifacts do
    Policy.bundle_artifacts()
  end

  def organization_policy_bundle(id, approval_policy, opts \\ []) do
    Policy.organization_policy_bundle(id, approval_policy, opts)
  end

  def normalize_approval_policy(policy) do
    Policy.normalize_approval_policy(policy)
  end

  def policy_decision(approval_requirements, risk_indicators, branch, candidate_plan, policy) do
    Policy.decide(approval_requirements, risk_indicators, branch, candidate_plan, policy)
  end

  def validation_registry do
    Validation.registry()
  end

  def validation_record(id_or_module) do
    Validation.record(id_or_module)
  end

  def validation_records_for_result_set(result_set) do
    Validation.records_for_result_set(result_set)
  end

  def validation_model_acceptance_report(models, opts \\ []) do
    Validation.model_acceptance_report(models, opts)
  end

  def validation_safety_case_summary(evidence, opts \\ []) do
    Validation.safety_case_summary(evidence, opts)
  end

  def validation_schema_migration_report(opts \\ []) do
    Validation.schema_migration_report(opts)
  end

  def validation_tolerance_policy do
    Validation.tolerance_policy()
  end

  def backend_acceptance_policy do
    Validation.backend_acceptance_policy()
  end

  def backend_acceptance_evidence(implementation) do
    Validation.backend_acceptance_evidence(implementation)
  end

  def dependency_policy do
    Validation.dependency_policy()
  end

  def accepted_planning_state(estimates, opts \\ []) do
    OrbitData.accepted_planning_state(estimates, opts)
  end

  def environment_models(%{assumptions: _assumptions} = result_set),
    do: Environment.records_for_result_set(result_set)

  def environment_models(%{"assumptions" => assumptions}) when is_map(assumptions),
    do: Environment.records_for_assumptions(assumptions)

  def environment_models(%{} = assumptions), do: Environment.records_for_assumptions(assumptions)

  def fixed_sun_direction(direction \\ {1.0, 0.0, 0.0}, opts \\ []) do
    Environment.fixed_sun_direction(direction, opts)
  end

  def constant_earth_rotation(opts \\ []) do
    Environment.constant_earth_rotation(opts)
  end

  def validate_environment_model_capability(record) do
    Environment.validate_capability(record)
  end

  def environment_model_capabilities do
    Environment.model_capabilities()
  end

  def environment_provider_capabilities do
    Environment.provider_capabilities()
  end

  def configured_environment_provider_capability(provider, opts \\ []) do
    Environment.configured_provider_capability(provider, opts)
  end

  def fetch_tabular_earth_orientation_from_file(path, content_identity, opts \\ []) do
    Environment.fetch_tabular_earth_orientation_from_file(path, content_identity, opts)
  end

  def validate_environment_provider_capability(record) do
    Environment.validate_provider_capability(record)
  end

  def environment_provider_covers_time_span?(record, request) do
    Environment.provider_covers_time_span?(record, request)
  end

  def environment_provider_supports_request?(record, request) do
    Environment.provider_supports_request?(record, request)
  end

  def configured_environment_provider_supports_request?(provider, request, opts \\ []) do
    Environment.configured_provider_supports_request?(provider, request, opts)
  end

  def environment_provider_capabilities_for_request(request) do
    Environment.provider_capabilities_for_request(request)
  end

  def frame_transform_provider_policy(provider, opts \\ []) do
    FrameTransform.provider_policy(provider, opts)
  end

  def transform_state_frame(state, target_frame, central_body, provider_policy) do
    FrameTransform.transform(state, target_frame, central_body, provider_policy)
  end

  def subsystem_model_capabilities do
    SubsystemModel.capabilities()
  end

  def battery_energy_storage_model(opts \\ []) do
    SubsystemModel.battery_energy_storage(opts)
  end

  def data_storage_buffer_model(opts \\ []) do
    SubsystemModel.data_storage_buffer(opts)
  end

  def validate_subsystem_model_capability(record) do
    SubsystemModel.validate_capability(record)
  end

  def import_orbit_data(source, opts \\ []) do
    OrbitData.import_orbit_data(source, opts)
  end

  def import_orbit_data_from_file(path, content_identity, opts \\ []) do
    OrbitData.import_orbit_data_from_file(path, content_identity, opts)
  end

  def import_ccsds_opm(kvn, opts \\ []) do
    OrbitData.import_ccsds_opm(kvn, opts)
  end

  def import_ccsds_oem(kvn, opts \\ []) do
    OrbitData.import_ccsds_oem(kvn, opts)
  end

  def export_orbit_data_json(artifact) do
    OrbitData.export_simple_json(artifact)
  end

  def export_ccsds_opm(artifact, opts \\ []) do
    OrbitData.export_ccsds_opm(artifact, opts)
  end

  def export_ccsds_oem(artifact, opts \\ []) do
    OrbitData.export_ccsds_oem(artifact, opts)
  end

  def inspect_tle(source, opts \\ []) do
    OrbitData.inspect_tle(source, opts)
  end

  def inspect_ccsds_omm(source, opts \\ []) do
    OrbitData.inspect_ccsds_omm(source, opts)
  end

  def orbital_elements(state, central_body_or_mu) do
    OrbitElements.from_state(state, central_body_or_mu)
  end

  def state_from_orbital_elements(elements, central_body_or_mu, opts \\ []) do
    OrbitElements.to_state(elements, central_body_or_mu, opts)
  end

  def units_policy, do: Units.policy()

  def operational_scale_targets, do: OperationalScale.targets()

  def operational_scale_comparison(level, observed) do
    OperationalScale.compare(level, observed)
  end

  def atmospheric_drag_acceleration(state, spacecraft, central_body, opts \\ []) do
    AtmosphericDrag.evaluate(state, spacecraft, central_body, opts)
  end

  def j2_drag_acceleration(state, spacecraft, central_body, opts \\ []) do
    J2Drag.acceleration_components(state, spacecraft, central_body, opts)
  end

  def study_benchmark_summary(artifact, opts \\ []) do
    StudyBenchmarkReport.summarize(artifact, opts)
  end

  def operational_scale_benchmark_trend_comparison(level, trend_summary) do
    OperationalScale.compare_benchmark_trend(level, trend_summary)
  end

  def compare_scenario_rankings(left_rows, right_rows, opts \\ []) do
    Comparison.compare_rankings(left_rows, right_rows, opts)
  end

  def ranking_comparison_report(left_rows, right_rows, opts \\ []) do
    Comparison.ranking_comparison_report(left_rows, right_rows, opts)
  end

  def pareto_frontier_report(rows, opts \\ []) do
    Comparison.pareto_frontier_report(rows, opts)
  end

  def explainable_local_search(seed_parameters, score_terms_fun, opts \\ []) do
    LocalSearch.explainable(seed_parameters, score_terms_fun, opts)
  end

  def certified_local_search(seed_parameters, source_evidence, evaluator_fun, opts) do
    LocalSearchCertificate.build(seed_parameters, source_evidence, evaluator_fun, opts)
  end

  def verify_local_search_certificate(
        certificate,
        seed_parameters,
        source_evidence,
        evaluator_fun,
        opts
      ) do
    LocalSearchCertificate.verify(
      certificate,
      seed_parameters,
      source_evidence,
      evaluator_fun,
      opts
    )
  end

  def evaluate_artifact_metric_constraints(artifact, constraints) do
    ArtifactMetric.evaluate_all(artifact, constraints)
  end

  def artifact_metric_constraint_report(artifact, constraints) do
    ArtifactMetric.report(artifact, constraints)
  end

  def campaign_local_constraint_report(
        candidates,
        timelines,
        constraints,
        resource_projection_report \\ nil,
        link_capacity_report \\ nil,
        opts \\ []
      ) do
    CampaignLocal.report(
      candidates,
      timelines,
      constraints,
      resource_projection_report,
      link_capacity_report,
      opts
    )
  end

  def reconcile_timeline_feedback(planned_activities, realized_activities, opts \\ []) do
    TimelineFeedbackReport.reconcile(planned_activities, realized_activities, opts)
  end

  def timeline_operational_feedback(report_or_rows) do
    TimelineFeedback.operational_feedback(report_or_rows)
  end

  def timeline_activity_state(planned_activity, realized_activity, opts \\ []) do
    TimelineFeedback.activity_state(planned_activity, realized_activity, opts)
  end

  def normalize_realized_timeline_activity(activity, opts \\ []) do
    TimelineFeedback.normalize_realized_activity(activity, opts)
  end

  def normalize_realized_timeline_activities(activities, opts \\ []) do
    TimelineFeedback.normalize_realized_activities(activities, opts)
  end

  def operational_timeline_report(activities, opts \\ []) do
    Timeline.operational_report(activities, opts)
  end

  def candidate_rejection_report(candidate_activities, opts \\ []) do
    OrbitalDynamics.CampaignPlanner.CandidateRejection.candidate_rejection_report(
      candidate_activities,
      opts
    )
  end

  def provider_counteroffer_report(station_calendar_or_report, opts \\ []) do
    StationCalendar.provider_counteroffer_report(station_calendar_or_report, opts)
  end

  def provider_counteroffer_review_summary(station_calendar_or_report, opts \\ []) do
    StationCalendar.provider_counteroffer_review_summary(station_calendar_or_report, opts)
  end

  def provider_counteroffer_import_readiness_summary(station_calendar_or_report, opts \\ []) do
    StationCalendar.provider_counteroffer_import_readiness_summary(
      station_calendar_or_report,
      opts
    )
  end

  def provider_counteroffer_plan_impact_summary(station_calendar_or_report, opts \\ []) do
    StationCalendar.provider_counteroffer_plan_impact_summary(station_calendar_or_report, opts)
  end

  def station_reservation_review_summary(station_calendar_or_report, opts \\ []) do
    StationCalendar.reservation_review_summary(station_calendar_or_report, opts)
  end

  def station_reservation_review_summary(contacts, station_calendar, opts) do
    StationCalendar.reservation_review_summary(contacts, station_calendar, opts)
  end

  def station_reservation_hold_summary(station_calendar_or_report, opts \\ []) do
    StationCalendar.reservation_hold_summary(station_calendar_or_report, opts)
  end

  def station_reservation_hold_summary(contacts, station_calendar, opts) do
    StationCalendar.reservation_hold_summary(contacts, station_calendar, opts)
  end

  def station_reservation_hold_import_readiness_summary(station_calendar_or_report, opts \\ []) do
    StationCalendar.reservation_hold_import_readiness_summary(station_calendar_or_report, opts)
  end

  def station_reservation_hold_import_readiness_summary(contacts, station_calendar, opts) do
    StationCalendar.reservation_hold_import_readiness_summary(contacts, station_calendar, opts)
  end

  def normalize_timeline_activity(activity, opts \\ []) do
    Orbital.Activity.Normalize.normalize_activity(activity, opts)
  end

  def normalize_timeline_activities(activities, opts \\ []) do
    Orbital.Activity.Normalize.normalize_activities(activities, opts)
  end

  def activity_templates do
    ActivityTemplateCatalog.templates()
  end

  def activity_template(id_or_activity_type) when is_binary(id_or_activity_type) do
    ActivityTemplateCatalog.template(id_or_activity_type)
  end

  def activity_template(_id_or_activity_type), do: :error

  def activity_from_template(template_or_id, fields \\ %{})

  def activity_from_template(template_or_id, fields) when is_map(fields) do
    ActivityTemplateCatalog.activity(template_or_id, fields)
  end

  def activity_from_template(_template_or_id, _fields),
    do: {:error, %{reason: "invalid_activity_template_fields"}}

  def timeline_diff_report(timeline_diff_report) do
    Timeline.diff_report(timeline_diff_report)
  end

  def timeline_diff_report(source_activities, replacement_activities, opts \\ []) do
    Timeline.diff_report(source_activities, replacement_activities, opts)
  end

  def timeline_diff_summary(timeline_diff_report) do
    Timeline.diff_summary(timeline_diff_report)
  end

  def timeline_diff_summary(source_activities, replacement_activities, opts \\ []) do
    Timeline.diff_summary(source_activities, replacement_activities, opts)
  end

  def timeline_identity(activity) do
    Orbital.Activity.Normalize.timeline_identity(activity)
  end

  def timeline_activity_context(activity) do
    Orbital.Activity.Normalize.activity_context(activity)
  end

  def timeline_activity_precondition_summary(activity) do
    Timeline.activity_precondition_summary(activity)
  end

  def timeline_link(source_activity, replacement_activity) do
    Timeline.timeline_link(source_activity, replacement_activity)
  end

  def timeline_activity_transition(source_activity, replacement_activity) do
    Timeline.activity_transition(source_activity, replacement_activity)
  end

  def timeline_activity_status_state(planned_activity, realized_activity) do
    Timeline.activity_status_state(planned_activity, realized_activity)
  end

  def timeline_activity_approval_state(planned_activity, realized_activity) do
    Timeline.activity_approval_state(planned_activity, realized_activity)
  end

  def timeline_activity_lifecycle_state(planned_activity, realized_activity) do
    Timeline.activity_lifecycle_state(planned_activity, realized_activity)
  end

  def timeline_lifecycle_state_summary(planned_activities, realized_activities, opts \\ []) do
    Timeline.lifecycle_state_summary(planned_activities, realized_activities, opts)
  end

  def timeline_status_transition(source_activity, replacement_activity) do
    Timeline.status_transition(source_activity, replacement_activity)
  end

  def timeline_approval_transition(source_activity, replacement_activity) do
    Timeline.approval_transition(source_activity, replacement_activity)
  end

  def timeline_transition_activity_status(activity, status, opts \\ []) do
    Timeline.transition_activity_status(activity, status, opts)
  end

  def timeline_transition_activity_status!(activity, status, opts \\ []) do
    Timeline.transition_activity_status!(activity, status, opts)
  end

  def timeline_transition_activity_approval_status(activity, approval_status, opts \\ []) do
    Timeline.transition_activity_approval_status(activity, approval_status, opts)
  end

  def timeline_transition_activity_approval_status!(activity, approval_status, opts \\ []) do
    Timeline.transition_activity_approval_status!(activity, approval_status, opts)
  end

  def timeline_apply_lifecycle_event(activity, event, opts \\ []) do
    Timeline.apply_lifecycle_event(activity, event, opts)
  end

  def timeline_apply_lifecycle_event!(activity, event, opts \\ []) do
    Timeline.apply_lifecycle_event!(activity, event, opts)
  end

  def timeline_transition_decision(source_activity, replacement_activity, opts \\ []) do
    Timeline.transition_decision(source_activity, replacement_activity, opts)
  end

  def timeline_transition_application(source_activity, replacement_activity, opts \\ []) do
    Timeline.transition_application(source_activity, replacement_activity, opts)
  end

  def timeline_transition_application_summary(transition_application_report) do
    Timeline.transition_application_summary(transition_application_report)
  end

  def timeline_transition_application_summary(
        source_activities,
        replacement_activities,
        opts \\ []
      ) do
    Timeline.transition_application_summary(source_activities, replacement_activities, opts)
  end

  def timeline_transition_application_report(transition_application_report) do
    Timeline.transition_application_report(transition_application_report)
  end

  def timeline_transition_application_report(
        source_activities,
        replacement_activities,
        opts \\ []
      ) do
    Timeline.transition_application_report(source_activities, replacement_activities, opts)
  end

  def timeline_replay_transition_application_report(
        source_activities,
        replacement_activities,
        replay_report,
        opts \\ []
      ) do
    Timeline.replay_transition_application_report(
      source_activities,
      replacement_activities,
      replay_report,
      opts
    )
  end

  def timeline_transition_selected_activities(transition_application_report) do
    Timeline.transition_selected_activities(transition_application_report)
  end

  def timeline_transition_selected_activities(
        source_activities,
        replacement_activities,
        opts \\ []
      ) do
    Timeline.transition_selected_activities(source_activities, replacement_activities, opts)
  end

  def timeline_protection_decision(activity, opts \\ []) do
    Timeline.protection_decision(activity, opts)
  end

  def timeline_preservation_status(activity, opts \\ []) do
    Timeline.preservation_status(activity, opts)
  end

  def timeline_preservation_report(activities, opts \\ []) do
    Timeline.preservation_report(activities, opts)
  end

  def timeline_dependency_impact_summary(source_activities, replacement_activities, opts \\ []) do
    Timeline.dependency_impact_summary(source_activities, replacement_activities, opts)
  end

  def timeline_publication_summary(source_artifact, opts \\ []) do
    Timeline.publication_summary(source_artifact, opts)
  end

  def timeline_integrity_report(activities, opts \\ []) do
    Timeline.integrity_report(activities, opts)
  end

  def command_window_report(command_window_report) do
    CommandWindow.report(command_window_report)
  end

  def command_window_report(activities, opts) do
    CommandWindow.report(activities, opts)
  end

  def contact_intents_from_activities(activities, opts \\ []) do
    ContactIntent.from_activities(activities, opts)
  end

  def contact_intent_summary(contact_intents) do
    ContactIntent.summary(contact_intents)
  end

  def contact_intent_summary(activities, opts) do
    ContactIntent.summary(activities, opts)
  end

  def contact_intent_from_activity!(activity) do
    ContactIntent.from_activity!(activity)
  end

  def station_calendar_report(station_calendar_report) do
    StationCalendar.report(station_calendar_report)
  end

  def station_calendar_report(contacts, station_calendar, opts \\ []) do
    StationCalendar.report(contacts, station_calendar, opts)
  end

  def station_calendar_precedence_summary(station_calendar_report) do
    StationCalendar.precedence_summary(station_calendar_report)
  end

  def station_calendar_precedence_summary(contacts, station_calendar, opts) do
    StationCalendar.precedence_summary(contacts, station_calendar, opts)
  end

  def station_reservation_report(station_calendar_report, opts \\ []) do
    StationCalendar.reservation_report(station_calendar_report, opts)
  end

  def station_reservation_report(contacts, station_calendar, opts) do
    StationCalendar.reservation_report(contacts, station_calendar, opts)
  end

  def station_calendar_ground_network(provider) do
    StationCalendar.to_ground_network(provider)
  end

  def contact_contention_report(contact_contention_report) do
    ContactContention.report(contact_contention_report)
  end

  def contact_contention_report(contacts, opts) do
    ContactContention.report(contacts, opts)
  end

  def annotate_contact_contention(contacts, opts \\ []) do
    ContactContention.annotate_contacts(contacts, opts)
  end

  def contact_contention_resolution_report(contact_contention_resolution_report) do
    ContactContention.resolution_report(contact_contention_resolution_report)
  end

  def contact_contention_resolution_report(contacts, contention_report, opts \\ []) do
    ContactContention.resolution_report(contacts, contention_report, opts)
  end

  def contact_contention_resolution_summary(contact_contention_resolution_report) do
    ContactContention.resolution_summary(contact_contention_resolution_report)
  end

  def contact_contention_resolution_summary(contacts, contention_report, opts \\ []) do
    ContactContention.resolution_summary(contacts, contention_report, opts)
  end

  def allocate_contacts(contacts, ground_network \\ [], opts \\ []) do
    ContactAllocation.allocate_contacts(contacts, ground_network, opts)
  end

  def contact_allocation_report(contact_allocation_report) do
    ContactAllocation.report(contact_allocation_report)
  end

  def contact_allocation_report(contacts, ground_network, opts \\ []) do
    ContactAllocation.report(contacts, ground_network, opts)
  end

  def contact_allocation_summary(contact_allocation_report) do
    ContactAllocation.summary(contact_allocation_report)
  end

  def contact_allocation_summary(contact_allocation_report, opts)
      when is_map(contact_allocation_report) and is_list(opts) do
    ContactAllocation.summary(contact_allocation_report, opts)
  end

  def contact_allocation_summary(contacts, ground_network) do
    ContactAllocation.summary(contacts, ground_network, [])
  end

  def contact_allocation_summary(contacts, ground_network, opts) do
    ContactAllocation.summary(contacts, ground_network, opts)
  end

  def contact_allocation_station_pressure_summary(contact_allocation_report) do
    ContactAllocation.station_pressure_summary(contact_allocation_report)
  end

  def contact_allocation_station_pressure_summary(contact_allocation_report, opts)
      when is_map(contact_allocation_report) and is_list(opts) do
    ContactAllocation.station_pressure_summary(contact_allocation_report, opts)
  end

  def contact_allocation_station_pressure_summary(contacts, ground_network) do
    ContactAllocation.station_pressure_summary(contacts, ground_network, [])
  end

  def contact_allocation_station_pressure_summary(contacts, ground_network, opts) do
    ContactAllocation.station_pressure_summary(contacts, ground_network, opts)
  end

  def contact_allocation_capacity_pack_summary(contact_allocation_report) do
    ContactAllocation.capacity_pack_summary(contact_allocation_report)
  end

  def contact_allocation_capacity_pack_summary(contact_allocation_report, opts)
      when is_map(contact_allocation_report) and is_list(opts) do
    ContactAllocation.capacity_pack_summary(contact_allocation_report, opts)
  end

  def contact_allocation_capacity_pack_summary(contacts, ground_network) do
    ContactAllocation.capacity_pack_summary(contacts, ground_network, [])
  end

  def contact_allocation_capacity_pack_summary(contacts, ground_network, opts) do
    ContactAllocation.capacity_pack_summary(contacts, ground_network, opts)
  end

  def contact_allocation_reservation_conflict_summary(contact_allocation_report) do
    ContactAllocation.reservation_conflict_summary(contact_allocation_report)
  end

  def contact_allocation_reservation_conflict_summary(contact_allocation_report, opts)
      when is_map(contact_allocation_report) and is_list(opts) do
    ContactAllocation.reservation_conflict_summary(contact_allocation_report, opts)
  end

  def contact_allocation_reservation_conflict_summary(contacts, ground_network) do
    ContactAllocation.reservation_conflict_summary(contacts, ground_network, [])
  end

  def contact_allocation_reservation_conflict_summary(contacts, ground_network, opts) do
    ContactAllocation.reservation_conflict_summary(contacts, ground_network, opts)
  end

  def contact_allocation_provider_reservation_request_summary(contact_allocation_report) do
    ContactAllocation.provider_reservation_request_summary(contact_allocation_report)
  end

  def contact_allocation_provider_reservation_request_summary(contact_allocation_report, opts)
      when is_map(contact_allocation_report) and is_list(opts) do
    ContactAllocation.provider_reservation_request_summary(contact_allocation_report, opts)
  end

  def contact_allocation_provider_reservation_request_summary(contacts, ground_network) do
    ContactAllocation.provider_reservation_request_summary(contacts, ground_network, [])
  end

  def contact_allocation_provider_reservation_request_summary(contacts, ground_network, opts) do
    ContactAllocation.provider_reservation_request_summary(contacts, ground_network, opts)
  end

  def downlink_link_budget(contact, params) do
    DownlinkLinkBudget.build(contact, params)
  end

  def link_capacity_report(link_capacity_report) do
    LinkCapacity.report(link_capacity_report)
  end

  def link_capacity_report(contacts, selected_contacts, opts \\ []) do
    LinkCapacity.report(contacts, selected_contacts, opts)
  end

  def link_capacity_summary(link_capacity_report) do
    LinkCapacity.summary(link_capacity_report)
  end

  def link_capacity_summary(contacts, selected_contacts, opts \\ []) do
    LinkCapacity.summary(contacts, selected_contacts, opts)
  end

  def relay_data_path_summary(routes, opts \\ []) do
    LinkCapacity.relay_data_path_summary(routes, opts)
  end

  def filter_contact_candidates(candidates, ground_network, opts \\ []) do
    ContactFilter.filter_candidates(candidates, ground_network, opts)
  end

  def contact_filter_report(contact_filter_report) do
    ContactFilter.report(contact_filter_report)
  end

  def contact_filter_report(candidates, ground_network, opts \\ []) do
    ContactFilter.report(candidates, ground_network, opts)
  end

  def filter_resource_candidates(candidates, summaries, opts \\ []) do
    ResourceFilter.filter_candidates(candidates, summaries, opts)
  end

  def resource_filter_policy(policy) do
    ResourceFilter.resource_filter_policy(policy)
  end

  def resource_summary_from_map!(source) do
    ResourceSummary.from_map!(source)
  end

  def resource_summary_to_map(summary) do
    ResourceSummary.to_map(summary)
  end

  def resource_summaries_to_maps(summaries) do
    ResourceSummary.to_maps(summaries)
  end

  def resource_summary_roll_forward(summary, selected_activities, opts \\ []) do
    ResourceProjection.roll_forward(summary, selected_activities, opts)
  end

  def resource_filter_report(resource_filter_report) do
    ResourceFilter.report(resource_filter_report)
  end

  def resource_filter_report(candidates, summaries, opts \\ []) do
    ResourceFilter.report(candidates, summaries, opts)
  end

  def resource_filter_summary(resource_filter_report) do
    ResourceFilter.summary(resource_filter_report)
  end

  def resource_filter_summary(resource_filter_report, opts)
      when is_map(resource_filter_report) and is_list(opts) do
    ResourceFilter.summary(resource_filter_report, opts)
  end

  def resource_filter_summary(candidates, summaries) do
    ResourceFilter.summary(candidates, summaries, [])
  end

  def resource_filter_summary(candidates, summaries, opts) do
    ResourceFilter.summary(candidates, summaries, opts)
  end

  def resource_projection_report(resource_projection_report) do
    ResourceProjection.report(resource_projection_report)
  end

  def resource_projection_report(activities, summaries, opts \\ []) do
    ResourceProjection.report(activities, summaries, opts)
  end

  def resource_projection_flow_report(resource_projection_report) do
    ResourceProjection.flow_report(resource_projection_report)
  end

  def resource_projection_flow_report(activities, summaries, opts \\ []) do
    ResourceProjection.flow_report(activities, summaries, opts)
  end

  def resource_projection_flow_summary(resource_projection_report) do
    ResourceProjection.flow_summary(resource_projection_report)
  end

  def resource_state_trace(selected_activities, initial_resource_summary, opts \\ []) do
    ResourceStateTrace.trace(selected_activities, initial_resource_summary, opts)
  end

  def maneuver_review_report(recommendations, opts \\ []) do
    ManeuverReview.report(recommendations, opts)
  end

  def operator_review_package(artifact), do: OperatorReview.from_artifact(artifact)

  def operator_review_package(artifact, opts), do: OperatorReview.from_artifact(artifact, opts)

  def scheduler_handoff_manifest(artifact, opts \\ []) do
    HandoffManifest.manifest(artifact, opts)
  end

  def operational_readiness_report(artifact, opts \\ []) do
    OperationalReadiness.report(artifact, opts)
  end

  def operational_import_eligibility(artifact, opts \\ []) do
    OperationalReadiness.import_eligibility(artifact, opts)
  end

  def operational_readiness_gate_summary(artifact, opts \\ []) do
    OperationalReadiness.gate_summary(artifact, opts)
  end

  def operational_execution_boundary_summary(artifact, opts \\ []) do
    OperationalReadiness.execution_boundary_summary(artifact, opts)
  end

  def operational_quality_gate_report(artifact, opts \\ []) do
    OperationalReadiness.quality_gate_report(artifact, opts)
  end

  def operational_quality_gate_summary(artifact, opts \\ []) do
    OperationalReadiness.quality_gate_summary(artifact, opts)
  end

  def operational_quality_gate_unavailable_resource_summary(artifact, opts \\ []) do
    OperationalReadiness.quality_gate_unavailable_resource_summary(artifact, opts)
  end

  def operational_quality_gate_operator_training_summary(artifact, opts \\ []) do
    OperationalReadiness.quality_gate_operator_training_summary(artifact, opts)
  end

  def operational_quality_gate_schema_validation_summary(artifact, opts \\ []) do
    OperationalReadiness.quality_gate_schema_validation_summary(artifact, opts)
  end

  def operational_quality_gate_import_readiness_summary(artifact, opts \\ []) do
    OperationalReadiness.quality_gate_import_readiness_summary(artifact, opts)
  end

  def compile_plan(%MissionPlan{} = plan) do
    MissionPlan.to_scenario(plan)
  end

  def access_windows(trajectory, ground_station, opts \\ []) do
    Orbital.Events.Events.Products.access(
      trajectory,
      Keyword.put(opts, :ground_station, ground_station)
    )
  end

  def refine_access_boundary(before_state, after_state, ground_station, opts \\ []) do
    AccessWindows.refine_aos_los_boundary(before_state, after_state, ground_station, opts)
  end

  def eclipse_intervals(trajectory, opts \\ []) do
    Orbital.Events.Events.Products.eclipse(trajectory, opts)
  end

  def refine_eclipse_boundary(before_state, after_state, opts \\ []) do
    Eclipses.refine_eclipse_boundary(before_state, after_state, opts)
  end

  def target_visibility_windows(trajectory, target, opts \\ []) do
    Orbital.Events.Events.Products.visibility(
      trajectory,
      Keyword.put(opts, :target, target)
    )
  end

  def refine_target_visibility_boundary(before_state, after_state, target, opts \\ []) do
    TargetVisibility.refine_visibility_boundary(before_state, after_state, target, opts)
  end

  def refine_ground_track_crossing_boundary(before_state, after_state, opts \\ []) do
    GroundTrackCrossings.refine_crossing_boundary(before_state, after_state, opts)
  end

  def latitude_crossings(trajectory, latitude_deg, opts \\ []) do
    Orbital.Events.Events.Products.crossing(
      trajectory,
      opts |> Keyword.put(:crossing, :latitude) |> Keyword.put(:latitude_deg, latitude_deg)
    )
  end

  def longitude_crossings(trajectory, longitude_deg, opts \\ []) do
    Orbital.Events.Events.Products.crossing(
      trajectory,
      opts |> Keyword.put(:crossing, :longitude) |> Keyword.put(:longitude_deg, longitude_deg)
    )
  end
end
