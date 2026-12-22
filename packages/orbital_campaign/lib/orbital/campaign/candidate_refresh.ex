defmodule Orbital.Campaign.CandidateRefresh do
  @moduledoc """
  Builds `candidate_refresh.v2` artifacts from refreshed study results.

  V1 is deliberately a transparent vertical slice: accepted planning-state
  snapshots are propagated by the study pipeline, event windows are copied from
  existing detectors, and candidate activities use the same deterministic
  scoring conventions as campaign V1.
  """

  alias Orbital.Campaign.CandidateRefresh.Build
  alias Orbital.Campaign.CandidateRefresh.Capabilities
  alias Orbital.CampaignEvidence.CandidateRefresh.ModelLimits
  alias Orbital.Campaign.CandidateRefresh.Runner
  alias Orbital.CampaignEvidence.Families.SourceReportSummary

  alias Orbital.CampaignEvidence.Families.TimelinePreservation.Input,
    as: TimelinePreservationInput

  alias Orbital.CampaignEvidence.Families.Provenance

  alias Orbital.Studies.ResultSet

  @doc """
  Declares the candidate-refresh artifact model and known limits.
  """
  def capabilities do
    Capabilities.capabilities()
  end

  @doc """
  Builds a JSON-serializable candidate refresh artifact.
  """
  def build(%ResultSet{} = result_set, opts \\ []) do
    Build.build(result_set, opts)
  end

  @doc """
  Runs the opt-in, offline deterministic Earth J2/drag refresh bundle.

  Supply `eop` in the request or options with exact ASCII records, a SHA-256 pin,
  format and column set. See `Orbital.Astro.EarthOrientation.Finals2000A.excerpt/3`.
  The optional `co_rotation_rate_rad_s` controls only atmospheric drag.

  Returns `{:ok, artifact}` or a typed stage error. The legacy `build/2`
  composition boundary is unchanged and remains available for callers that
  already supply a result set.
  """
  def run(refresh, opts \\ []) do
    Runner.run(refresh, opts)
  end

  @doc """
  Builds an artifact-only summary of candidate-refresh source-report provenance.
  """
  def source_report_summary(refresh_or_artifact),
    do: SourceReportSummary.build(refresh_or_artifact)

  @doc """
  Builds a compact branch-local candidate-diff replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  candidates, select candidates, or write to the scheduler.
  """
  def candidate_diff_replay_summary(refresh_or_artifact) do
    Provenance.replay(:candidate_diff, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local candidate-rejection replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  candidates, select candidates, import rejected candidates, or write to
  the scheduler.
  """
  def candidate_rejection_replay_summary(refresh_or_artifact) do
    Provenance.replay(:candidate_rejection, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local provider-counteroffer replay summary.

  The summary is derived from candidate-refresh source-report provenance. It
  does not replay refresh generation, accept counteroffers, mutate schedules,
  approve imports, or write to the scheduler.
  """
  def provider_counteroffer_replay_summary(refresh_or_artifact) do
    Provenance.replay(:provider_counteroffer, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local contact-contention replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  contact allocation, select candidates, approve imports, or write to the scheduler.
  """
  def contact_contention_replay_summary(refresh_or_artifact) do
    Provenance.replay(:contact_contention, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local contact-contention-resolution replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  contact allocation, select candidates, approve imports, or write to the scheduler.
  """
  def contact_contention_resolution_replay_summary(refresh_or_artifact) do
    Provenance.replay(:contact_contention_resolution, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local contact-allocation replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  contact allocation, select candidates, approve imports, or write to the scheduler.
  """
  def contact_allocation_replay_summary(refresh_or_artifact) do
    Provenance.replay(:contact_allocation, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local link-capacity replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  contact allocation, select candidates, approve imports, or write to the scheduler.
  """
  def link_capacity_replay_summary(refresh_or_artifact) do
    Provenance.replay(:link_capacity, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local contact-filter replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  contact allocation, select candidates, approve imports, or write to the scheduler.
  """
  def contact_filter_replay_summary(refresh_or_artifact) do
    Provenance.replay(:contact_filter, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local resource-filter replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  resource filtering, select candidates, approve imports, or write to the scheduler.
  """
  def resource_filter_replay_summary(refresh_or_artifact) do
    Provenance.replay(:resource_filter, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local resource-projection replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  resource projection, select candidates, approve imports, or write to the scheduler.
  """
  def resource_projection_replay_summary(refresh_or_artifact) do
    Provenance.replay(:resource_projection, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local storage/downlink pressure replay summary.

  The summary composes contact-allocation, link-capacity, and
  resource-projection source-report provenance. It does not replay refresh
  generation, mutate projections or allocations, select candidates, approve
  imports, or write to the scheduler.
  """
  def storage_downlink_pressure_replay_summary(refresh_or_artifact) do
    Provenance.replay(:storage_downlink_pressure, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local station-calendar replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  station calendars or schedules, select candidates, approve imports, or write
  to the scheduler.
  """
  def station_calendar_replay_summary(refresh_or_artifact) do
    Provenance.replay(:station_calendar, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local station-reservation replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not reserve provider time, mutate station
  calendars or schedules, select candidates, approve imports, write to the scheduler,
  or regenerate candidates.
  """
  def station_reservation_replay_summary(refresh_or_artifact) do
    Provenance.replay(:station_reservation, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local command-window replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, execute
  commands, select candidates, approve imports, or write to the scheduler.
  """
  def command_window_replay_summary(refresh_or_artifact) do
    Provenance.replay(:command_window, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local maneuver-review replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, execute
  maneuvers, select candidates, approve imports, or write to the scheduler.
  """
  def maneuver_review_replay_summary(refresh_or_artifact) do
    Provenance.replay(:maneuver_review, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local contact-intent replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, generate
  contacts, select candidates, approve imports, or write to the scheduler.
  """
  def contact_intent_replay_summary(refresh_or_artifact) do
    Provenance.replay(:contact_intent, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline activity-state replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not apply activity-state changes, mutate
  timelines, select candidates, approve imports, execute commands, or write to
  the scheduler.
  """
  def timeline_activity_state_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_activity_state, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline activity-status-state replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not apply status changes, mutate
  timelines, select candidates, approve imports, execute commands, or write to
  the scheduler.
  """
  def timeline_activity_status_state_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_activity_status_state, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline activity-approval-state replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not apply approval changes, mutate
  timelines, select candidates, approve imports, execute commands, or write to
  the scheduler.
  """
  def timeline_activity_approval_state_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_activity_approval_state, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline activity-lifecycle-state replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not apply lifecycle-state changes, mutate
  timelines, select candidates, approve imports, execute commands, or write to
  the scheduler.
  """
  def timeline_activity_lifecycle_state_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_activity_lifecycle_state, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline activity-precondition replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not evaluate preconditions, mutate
  timelines, select candidates, approve imports, execute commands, reserve
  resources, or write to the scheduler.
  """
  def timeline_activity_precondition_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_activity_precondition, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline-preservation replay summary.

  The summary is derived from candidate-refresh preservation review provenance.
  It prefers branch-local candidate-source preservation rows when present and
  falls back to candidate-refresh preservation review provenance. It does not
  apply preservation decisions, mutate timelines, select candidates, approve
  imports, execute commands, or write to the scheduler.
  """
  def timeline_preservation_replay_summary(refresh_or_artifact) do
    TimelinePreservationInput.replay(refresh_or_artifact)
  end

  @doc """
   Builds a compact branch-local timeline-diff replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  timelines, select candidates, approve imports, or write to the scheduler.
  """
  def timeline_diff_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_diff, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline-integrity replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  timelines, select candidates, approve imports, or write to the scheduler.
  """
  def timeline_integrity_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_integrity, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline lifecycle-state replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not apply lifecycle transitions, mutate
  timelines, select candidates, approve imports, write to the scheduler, or regenerate
  candidates.
  """
  def timeline_lifecycle_state_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_lifecycle_state, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline dependency-impact replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  timelines, select candidates, approve imports, or write to the scheduler.
  """
  def timeline_dependency_impact_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_dependency_impact, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline-publication replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not publish, notify, mutate timelines,
  select candidates, approve imports, or write to the scheduler.
  """
  def timeline_publication_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_publication, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline-transition-application replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, apply
  timeline transitions, select candidates, approve imports, or write to the scheduler.
  """
  def timeline_transition_application_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_transition_application, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local objective-gap replay summary.

  The summary is derived from candidate-refresh source-report provenance. It
  does not replay refresh generation, create objectives, score candidates,
  select candidates, approve imports, or write to the scheduler.
  """
  def objective_gap_replay_summary(refresh_or_artifact) do
    Provenance.replay(:objective_gap, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local constraint replay summary.

  The summary is derived from candidate-refresh source-report provenance. It
  does not replay refresh generation, create objectives, mutate resource state,
  select candidates, approve imports, or write to the scheduler.
  """
  def constraint_replay_summary(refresh_or_artifact) do
    Provenance.replay(:constraint, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local timeline-feedback replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, apply
  operational feedback, mutate timelines, select candidates, approve imports,
  or write to the scheduler.
  """
  def timeline_feedback_replay_summary(refresh_or_artifact) do
    Provenance.replay(:timeline_feedback, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local operational-timeline replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, apply
  operational feedback, mutate timelines, select candidates, approve imports,
  or write to the scheduler.
  """
  def operational_timeline_replay_summary(refresh_or_artifact) do
    Provenance.replay(:operational_timeline, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local operational-readiness replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  candidates, approve operator actions, or write to the scheduler.
  """
  def operational_readiness_replay_summary(refresh_or_artifact) do
    Provenance.replay(:operational_readiness, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local quality-gate replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  candidates, approve operator actions, or write to the scheduler.
  """
  def quality_gate_replay_summary(refresh_or_artifact) do
    Provenance.replay(:quality_gate, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local model-acceptance replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  candidates, certify models, approve imports, or write to the scheduler.
  """
  def model_acceptance_replay_summary(refresh_or_artifact) do
    Provenance.replay(:model_acceptance, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local validation-safety-case replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  candidates, certify safety cases, approve imports, or write to the scheduler.
  """
  def validation_safety_case_replay_summary(refresh_or_artifact) do
    Provenance.replay(:validation_safety_case, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local freshness replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  candidates, approve imports, or write to the scheduler.
  """
  def freshness_replay_summary(refresh_or_artifact) do
    Provenance.replay(:freshness, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local refresh-budget replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  candidates, approve imports, or write to the scheduler.
  """
  def refresh_budget_replay_summary(refresh_or_artifact) do
    Provenance.replay(:refresh_budget, refresh_or_artifact)
  end

  @doc """
  Builds a compact branch-local schema-validation replay summary.

  The summary is derived from candidate-refresh source-report summaries,
  preferring branch-local candidate-source summary metadata when present and
  falling back to provenance. It does not replay refresh generation, mutate
  candidates, approve imports, or write to the scheduler.
  """
  def schema_validation_replay_summary(refresh_or_artifact) do
    Provenance.replay(:schema_validation, refresh_or_artifact)
  end

  @doc """
  Returns the declared model limits for candidate-refresh artifacts and reports.
  """
  def model_limits do
    ModelLimits.strings()
  end
end
