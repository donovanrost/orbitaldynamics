defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Provenance

  alias __MODULE__.{
    Candidate,
    CommandWindow,
    Constraint,
    ContactContention,
    ContactContentionResolution,
    ContactFilter,
    ContactIntent,
    ManeuverReview,
    ModelAcceptance,
    ObjectiveGap,
    OperationalReadiness,
    OperationalTimeline,
    ProviderCounteroffer,
    QualityGate,
    ResourceFilter,
    ResourceProjection,
    StationCalendar,
    StationReservation,
    StorageDownlinkPressure,
    TimelineActivityLifecycleState,
    TimelineActivityPrecondition,
    TimelineActivitySingleState,
    TimelineActivityState,
    TimelineDependencyImpact,
    TimelineDiff,
    TimelineFeedback,
    TimelineIntegrity,
    TimelineLifecycleState,
    TimelinePreservation,
    TimelinePublication,
    TimelineTransitionApplication,
    Validation,
    ValidationSafetyCase
  }

  def candidate_diff(refresh_or_artifact) do
    Provenance.replay(:candidate_diff, refresh_or_artifact)
  end

  def candidate_rejection(refresh_or_artifact) do
    Provenance.replay(:candidate_rejection, refresh_or_artifact)
  end

  def provider_counteroffer(refresh_or_artifact) do
    Provenance.replay(:provider_counteroffer, refresh_or_artifact)
  end

  def contact_contention(refresh_or_artifact) do
    Provenance.replay(:contact_contention, refresh_or_artifact)
  end

  def contact_contention_resolution(refresh_or_artifact) do
    Provenance.replay(:contact_contention_resolution, refresh_or_artifact)
  end

  def contact_allocation(refresh_or_artifact) do
    Provenance.replay(:contact_allocation, refresh_or_artifact)
  end

  def link_capacity(refresh_or_artifact) do
    Provenance.replay(:link_capacity, refresh_or_artifact)
  end

  def contact_filter(refresh_or_artifact) do
    Provenance.replay(:contact_filter, refresh_or_artifact)
  end

  def resource_filter(refresh_or_artifact) do
    Provenance.replay(:resource_filter, refresh_or_artifact)
  end

  def resource_projection(refresh_or_artifact) do
    Provenance.replay(:resource_projection, refresh_or_artifact)
  end

  def storage_downlink_pressure(refresh_or_artifact) do
    StorageDownlinkPressure.replay(refresh_or_artifact)
  end

  def station_calendar(refresh_or_artifact) do
    Provenance.replay(:station_calendar, refresh_or_artifact)
  end

  def station_reservation(refresh_or_artifact) do
    Provenance.replay(:station_reservation, refresh_or_artifact)
  end

  def command_window(refresh_or_artifact) do
    Provenance.replay(:command_window, refresh_or_artifact)
  end

  def maneuver_review(refresh_or_artifact) do
    Provenance.replay(:maneuver_review, refresh_or_artifact)
  end

  def contact_intent(refresh_or_artifact) do
    Provenance.replay(:contact_intent, refresh_or_artifact)
  end

  def timeline_activity_state(refresh_or_artifact) do
    Provenance.replay(:timeline_activity_state, refresh_or_artifact)
  end

  def timeline_activity_status_state(refresh_or_artifact) do
    TimelineActivitySingleState.status(refresh_or_artifact)
  end

  def timeline_activity_approval_state(refresh_or_artifact) do
    TimelineActivitySingleState.approval(refresh_or_artifact)
  end

  def timeline_activity_lifecycle_state(refresh_or_artifact) do
    Provenance.replay(:timeline_activity_lifecycle_state, refresh_or_artifact)
  end

  def timeline_activity_precondition(refresh_or_artifact) do
    Provenance.replay(:timeline_activity_precondition, refresh_or_artifact)
  end

  def timeline_preservation(refresh_or_artifact) do
    TimelinePreservation.summary(refresh_or_artifact)
  end

  def timeline_diff(refresh_or_artifact) do
    Provenance.replay(:timeline_diff, refresh_or_artifact)
  end

  def timeline_integrity(refresh_or_artifact) do
    Provenance.replay(:timeline_integrity, refresh_or_artifact)
  end

  def timeline_lifecycle_state(refresh_or_artifact) do
    Provenance.replay(:timeline_lifecycle_state, refresh_or_artifact)
  end

  def timeline_dependency_impact(refresh_or_artifact) do
    Provenance.replay(:timeline_dependency_impact, refresh_or_artifact)
  end

  def timeline_publication(refresh_or_artifact) do
    Provenance.replay(:timeline_publication, refresh_or_artifact)
  end

  def timeline_transition_application(refresh_or_artifact) do
    Provenance.replay(:timeline_transition_application, refresh_or_artifact)
  end

  def objective_gap(refresh_or_artifact) do
    ObjectiveGap.replay(refresh_or_artifact)
  end

  def constraint(refresh_or_artifact) do
    Provenance.replay(:constraint, refresh_or_artifact)
  end

  def timeline_feedback(refresh_or_artifact) do
    Provenance.replay(:timeline_feedback, refresh_or_artifact)
  end

  def operational_timeline(refresh_or_artifact) do
    Provenance.replay(:operational_timeline, refresh_or_artifact)
  end

  def operational_readiness(refresh_or_artifact) do
    Provenance.replay(:operational_readiness, refresh_or_artifact)
  end

  def quality_gate(refresh_or_artifact) do
    Provenance.replay(:quality_gate, refresh_or_artifact)
  end

  def model_acceptance(refresh_or_artifact) do
    Provenance.replay(:model_acceptance, refresh_or_artifact)
  end

  def validation_safety_case(refresh_or_artifact) do
    Provenance.replay(:validation_safety_case, refresh_or_artifact)
  end

  def freshness(refresh_or_artifact) do
    Provenance.replay(:freshness, refresh_or_artifact)
  end

  def refresh_budget(refresh_or_artifact) do
    Provenance.replay(:refresh_budget, refresh_or_artifact)
  end

  def schema_validation(refresh_or_artifact) do
    Provenance.replay(:schema_validation, refresh_or_artifact)
  end
end
