//! Strategic branch objectives in input order. The caller selects trusted
//! evidence, assigns risk labels and enforces approval and eligibility policy.
#![forbid(unsafe_code)]

pub mod number;
pub use number::Number;
use std::collections::{HashMap, HashSet};
use Number::{Float, Integer};

#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    Overflow,
    NonFinite,
    InvalidProbability,
    MissingObjective,
    InvalidCount,
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Self::Overflow => "integer arithmetic overflow",
            Self::NonFinite => "non-finite value in strategy calculation",
            Self::InvalidProbability => "branch probability outside [0, 1]",
            Self::MissingObjective => "missing downlink objective or prior-plan default",
            Self::InvalidCount => "invalid evidence count",
        })
    }
}
impl std::error::Error for Error {}

/// The discriminant is the position in the ordered fold. The final three
/// terms are outputs only, never added to the raw score.
macro_rules! terms {
    ($($key:ident => $name:literal),+ $(,)?) => {
        #[derive(Clone, Copy, Debug, PartialEq, Eq)]
        #[repr(usize)]
        pub enum Term { $($key),+ }
        impl Term {
            pub const ALL: [Self; 62] = [$(Self::$key),+];
            pub const fn name(self) -> &'static str {
                match self { $(Self::$key => $name),+ }
            }
        }
    }
}
terms! {
    MissionValueScore => "mission_value_score",
    CoverageScore => "coverage_score",
    RevisitScore => "revisit_score",
    LatencyPenalty => "latency_penalty",
    DownlinkCompletionScore => "downlink_completion_score",
    FuelPreservationScore => "fuel_preservation_score",
    ScheduleStabilityPenalty => "schedule_stability_penalty",
    AssetBalanceScore => "asset_balance_score",
    PriorityCommitmentScore => "priority_commitment_score",
    ResourceScore => "resource_score",
    FeedbackAdjustmentScore => "feedback_adjustment_score",
    ContactAllocationPressurePenalty => "contact_allocation_pressure_penalty",
    ProviderReservationRequestPressurePenalty => "provider_reservation_request_pressure_penalty",
    StationReservationConflictPressurePenalty => "station_reservation_conflict_pressure_penalty",
    CandidateDiffPressurePenalty => "candidate_diff_pressure_penalty",
    TimelineDiffPressurePenalty => "timeline_diff_pressure_penalty",
    LinkCapacityPressurePenalty => "link_capacity_pressure_penalty",
    ContactIntentPressurePenalty => "contact_intent_pressure_penalty",
    ContactContentionPressurePenalty => "contact_contention_pressure_penalty",
    OperationalReadinessPressurePenalty => "operational_readiness_pressure_penalty",
    ContactFilterPressurePenalty => "contact_filter_pressure_penalty",
    CommandWindowPressurePenalty => "command_window_pressure_penalty",
    ObjectiveGapPressurePenalty => "objective_gap_pressure_penalty",
    TimelineFeedbackPressurePenalty => "timeline_feedback_pressure_penalty",
    OperationalTimelinePressurePenalty => "operational_timeline_pressure_penalty",
    ManeuverReviewPressurePenalty => "maneuver_review_pressure_penalty",
    OperatorTrainingPressurePenalty => "operator_training_pressure_penalty",
    ImportReadinessPressurePenalty => "import_readiness_pressure_penalty",
    QualityGatePressurePenalty => "quality_gate_pressure_penalty",
    ApprovalBoundaryPressurePenalty => "approval_boundary_pressure_penalty",
    TimelineIntegrityPressurePenalty => "timeline_integrity_pressure_penalty",
    TimelineDependencyImpactPressurePenalty => "timeline_dependency_impact_pressure_penalty",
    TimelinePublicationPressurePenalty => "timeline_publication_pressure_penalty",
    TimelineTransitionApplicationPressurePenalty => "timeline_transition_application_pressure_penalty",
    TimelineActivityStatePressurePenalty => "timeline_activity_state_pressure_penalty",
    TimelineLifecyclePressurePenalty => "timeline_lifecycle_pressure_penalty",
    TimelinePreconditionPressurePenalty => "timeline_precondition_pressure_penalty",
    TimelinePreservationPressurePenalty => "timeline_preservation_pressure_penalty",
    TimelinePressurePenalty => "timeline_pressure_penalty",
    StorageDownlinkPressurePenalty => "storage_downlink_pressure_penalty",
    ResourceProjectionPressurePenalty => "resource_projection_pressure_penalty",
    ResourceFilterPressurePenalty => "resource_filter_pressure_penalty",
    ResourceAvailabilityPressurePenalty => "resource_availability_pressure_penalty",
    ResourceMarginPressurePenalty => "resource_margin_pressure_penalty",
    BatteryDepletionPressurePenalty => "battery_depletion_pressure_penalty",
    StationCalendarPressurePenalty => "station_calendar_pressure_penalty",
    StationReservationExpirationPressurePenalty => "station_reservation_expiration_pressure_penalty",
    CandidateRejectionPressurePenalty => "candidate_rejection_pressure_penalty",
    ProviderCounterofferPressurePenalty => "provider_counteroffer_pressure_penalty",
    ModelAcceptancePressurePenalty => "model_acceptance_pressure_penalty",
    ValidationSafetyCasePressurePenalty => "validation_safety_case_pressure_penalty",
    SchemaValidationPressurePenalty => "schema_validation_pressure_penalty",
    RefreshBudgetPressurePenalty => "refresh_budget_pressure_penalty",
    RefreshFreshnessPressurePenalty => "refresh_freshness_pressure_penalty",
    ValidationRefreshPressurePenalty => "validation_refresh_pressure_penalty",
    RelayDataPathPressurePenalty => "relay_data_path_pressure_penalty",
    ExecutionFeedbackPressurePenalty => "execution_feedback_pressure_penalty",
    RiskPenalty => "risk_penalty",
    ApprovalLoadPenalty => "approval_load_penalty",
    RawScore => "raw_score",
    BranchProbability => "branch_probability",
    ExpectedScore => "expected_score",
}

pub const PRESSURES: usize =
    Term::RiskPenalty as usize - Term::ContactAllocationPressurePenalty as usize;
pub fn pressure_terms() -> &'static [Term] {
    &Term::ALL[Term::ContactAllocationPressurePenalty as usize..Term::RiskPenalty as usize]
}

#[derive(Clone, Copy, Debug)]
pub enum ActivityKind<'a> {
    Observation {
        target: Option<&'a [u8]>,
        end_s: Number,
    },
    Downlink {
        start_s: Number,
    },
    Other,
}

#[derive(Clone, Copy, Debug)]
pub struct Activity<'a> {
    pub scenario: Option<&'a [u8]>,
    pub score: Number,
    pub kind: ActivityKind<'a>,
}

/// Matched contacts and decimal MB for one objective, in declaration order.
#[derive(Clone, Copy, Debug)]
pub struct Objective {
    pub required_contacts: Number,
    pub planned_contacts: u64,
    pub required_mb: Option<Number>,
    pub planned_mb: Number,
    pub contacts_declared: bool,
}

#[derive(Clone, Copy, Debug)]
pub struct Completion {
    pub required_contacts: Number,
    pub planned_contacts: u64,
    pub required_mb: Option<Number>,
    pub planned_mb: Number,
    pub ratio: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct Weights {
    pub mission_value: Number,
    pub coverage: Number,
    pub revisit: Number,
    pub latency: Number,
    pub downlink_completion: Number,
    pub fuel_preservation: Number,
    pub schedule_stability: Number,
    pub asset_balance: Number,
    pub priority_commitment: Number,
    pub risk: Number,
    pub approval_load: Number,
    pub probability: Number,
}

#[derive(Clone, Debug)]
pub struct Branch<'a> {
    pub activities: &'a [Activity<'a>],
    /// Include a default contact objective if none was declared.
    pub objectives: &'a [Objective],
    /// None if there are no required target IDs.
    pub priority_ratio: Option<f64>,
    pub fuel_mode: bool,
    pub fuel_margin: Number,
    pub churn_penalty: Number,
    pub move_penalty: Number,
    pub resource_adjustment: Number,
    pub feedback_adjustment: Number,
    pub risk_count: u64,
    /// Counts in [pressure_terms] order. A risk may match multiple kinds.
    pub pressures: [u64; PRESSURES],
    pub approvals: u64,
    pub probability: f64,
    pub weights: Weights,
}

#[derive(Debug)]
pub struct Outcome {
    pub targets: usize,
    pub revisits: usize,
    pub completion: Completion,
    values: [Number; Term::ALL.len()],
}
impl Outcome {
    pub fn term(&self, key: Term) -> Number {
        self.values[key as usize]
    }
    pub fn named(&self) -> impl Iterator<Item = (&'static str, Number)> + '_ {
        Term::ALL.into_iter().map(|t| (t.name(), self.term(t)))
    }
}

fn count(n: u64) -> Result<Number, Error> {
    i64::try_from(n).map(Integer).map_err(|_| Error::Overflow)
}

fn completion(rows: &[Objective]) -> Result<Completion, Error> {
    if rows.is_empty() {
        return Err(Error::MissingObjective);
    }
    let mut result = Completion {
        required_contacts: Integer(0),
        planned_contacts: 0,
        required_mb: None,
        planned_mb: Integer(0),
        ratio: 0.0,
    };
    for row in rows {
        result.required_contacts = result.required_contacts.plus(row.required_contacts)?;
        result.planned_contacts = result
            .planned_contacts
            .checked_add(row.planned_contacts)
            .ok_or(Error::Overflow)?;
        count(result.planned_contacts)?;
        result.planned_mb = result.planned_mb.plus(row.planned_mb)?;
        let mut ratio = 1.0_f64;
        let mut use_contacts = true;
        if let Some(mb) = row.required_mb {
            result.required_mb = Some(result.required_mb.unwrap_or(Integer(0)).plus(mb)?);
            if mb.as_f64() > 0.0 {
                ratio = Float(row.planned_mb.as_f64() / mb.as_f64())
                    .finite()?
                    .as_f64()
                    .min(1.0);
                use_contacts = row.contacts_declared;
            }
        }
        if use_contacts {
            let contacts =
                (row.planned_contacts as f64 / row.required_contacts.as_f64().max(1.0)).min(1.0);
            if contacts <= ratio {
                ratio = contacts;
            }
        }
        result.ratio += ratio;
    }
    result.ratio = Float(result.ratio).finite()?.as_f64() / rows.len() as f64;
    Ok(result)
}

/// Evaluate a strategy without sorting or dropping failed rows.
pub fn evaluate<'a>(
    branches: &'a [Branch<'a>],
) -> impl Iterator<Item = Result<Outcome, Error>> + 'a {
    branches.iter().map(Branch::score)
}

impl Branch<'_> {
    pub fn score(&self) -> Result<Outcome, Error> {
        use ActivityKind::*;
        let w = self.weights;
        if !(0.0..=1.0).contains(&self.probability) {
            return Err(Error::InvalidProbability);
        }
        let mut scenarios = HashMap::new();
        let mut links = HashMap::<_, Vec<Number>>::new();
        let mut observed = HashSet::new();
        let mut revisits = 0;
        let mut targets = 0;
        let mut latency = Integer(0);
        let mut mission = Integer(0);
        for a in self.activities {
            mission = mission.plus(a.score)?;
            if let Some(id) = a.scenario {
                *scenarios.entry(id).or_insert(0_usize) += 1;
            }
            if let Downlink { start_s } = a.kind {
                links.entry(a.scenario).or_default().push(start_s.finite()?);
            }
        }
        for a in self.activities {
            let Observation { target, end_s } = a.kind else {
                continue;
            };
            end_s.finite()?;
            if !observed.insert(target) {
                revisits += 1;
            } else if target.is_some() {
                targets += 1;
            }
            // Equal differences retain the first representation, even when
            // distinct start times round to the same difference.
            let mut best = None;
            for &start in links.get(&a.scenario).into_iter().flatten() {
                if start.compare(end_s)?.is_lt() {
                    continue;
                }
                let delta = start.minus(end_s)?;
                if let Some(previous) = best {
                    if !delta.compare(previous)?.is_lt() {
                        continue;
                    }
                }
                best = Some(delta);
            }
            latency = latency.plus(best.unwrap_or(Float(0.0)))?;
        }
        let balance = match (scenarios.values().max(), scenarios.values().min()) {
            (Some(&max), Some(&min)) => 1.0 / (1.0 + max as f64 - min as f64),
            _ => 0.0,
        };
        let completion = completion(self.objectives)?;
        let fuel = if self.fuel_mode {
            self.fuel_margin
        } else {
            self.fuel_margin.times(Float(0.25))?
        };
        let mut values = [Integer(0); Term::ALL.len()];
        values[..Term::ContactAllocationPressurePenalty as usize].copy_from_slice(&[
            mission.times(w.mission_value)?,
            count(targets as u64)?.times(w.coverage)?,
            count(revisits as u64)?.times(w.revisit)?,
            latency.negative()?.times(w.latency)?,
            Float(completion.ratio).times(w.downlink_completion)?,
            fuel.times(w.fuel_preservation)?,
            self.churn_penalty
                .plus(self.move_penalty)?
                .times(w.schedule_stability)?,
            Float(balance).times(w.asset_balance)?,
            Float(self.priority_ratio.unwrap_or(0.0)).times(w.priority_commitment)?,
            self.resource_adjustment.finite()?,
            self.feedback_adjustment.finite()?,
        ]);
        let mut remaining = self.risk_count;
        for (&key, n) in pressure_terms().iter().zip(self.pressures) {
            if n > self.risk_count {
                return Err(Error::InvalidCount);
            }
            remaining = remaining.saturating_sub(n);
            values[key as usize] = count(n)?.negative()?.times(w.risk)?;
        }
        values[Term::RiskPenalty as usize] = count(remaining)?.negative()?.times(w.risk)?;
        values[Term::ApprovalLoadPenalty as usize] =
            count(self.approvals)?.negative()?.times(w.approval_load)?;
        let raw = values[1..Term::RawScore as usize]
            .iter()
            .copied()
            .try_fold(values[0], Number::plus)?;
        values[Term::RawScore as usize] = raw;
        values[Term::BranchProbability as usize] = Float(self.probability);
        values[Term::ExpectedScore as usize] =
            raw.times(Float(self.probability))?.times(w.probability)?;
        Ok(Outcome {
            targets,
            revisits,
            completion,
            values,
        })
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};
