//! Rank eligible replacement offers and score completed repairs.
//! The caller supplies policy and evidence and owns acceptance.
#![forbid(unsafe_code)]

pub mod replacement;

use orbital_campaign_strategy::Error as ArithmeticError;
pub use orbital_campaign_strategy::Number;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    Overflow,
    NonFinite,
}

impl From<ArithmeticError> for Error {
    fn from(error: ArithmeticError) -> Self {
        match error {
            ArithmeticError::Overflow => Self::Overflow,
            ArithmeticError::NonFinite => Self::NonFinite,
            _ => unreachable!("only Number arithmetic is used"),
        }
    }
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Self::Overflow => "integer overflow in repair objective",
            Self::NonFinite => "non-finite repair objective",
        })
    }
}
impl std::error::Error for Error {}

#[derive(Clone, Copy, Debug)]
pub struct Activity {
    pub score: Number,
    /// Seconds attributed to this activity, independent of its delta.
    pub schedule_churn_s: Number,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RepairAction {
    Moved,
    Replaced,
    Canceled,
    Suppressed,
    Unaffected,
}

#[derive(Clone, Copy, Debug)]
pub struct Weights {
    pub churn: Number,
    pub movement_per_second: Number,
    pub risk: Number,
}

pub const PRESSURES: usize = 14;

macro_rules! pressures {
    ($($kind:ident => $name:literal),+ $(,)?) => {
        /// Index into both the evidence counts and the optional penalties.
        #[derive(Clone, Copy, Debug, PartialEq, Eq)]
        #[repr(usize)]
        pub enum Pressure { $($kind),+ }
        impl Pressure {
            pub const ALL: [Self; PRESSURES] = [$(Self::$kind),+];
            pub const fn name(self) -> &'static str {
                match self { $(Self::$kind => concat!($name, "_pressure_penalty")),+ }
            }
        }
    }
}

pressures! {
    ResourceProjection => "resource_projection",
    LinkCapacity => "link_capacity",
    StationCalendar => "station_calendar",
    ContactFilter => "contact_filter",
    ContactAllocation => "contact_allocation",
    ContactContentionResolution => "contact_contention_resolution",
    ContactIntent => "contact_intent",
    ResourceFilter => "resource_filter",
    CandidateDiff => "candidate_diff",
    RefreshFreshness => "refresh_freshness",
    RefreshBudget => "refresh_budget",
    CandidateRejection => "candidate_rejection",
    OperationalReadiness => "operational_readiness",
    QualityGate => "quality_gate",
}

#[derive(Clone, Debug, PartialEq)]
pub struct Terms {
    pub activity_score: Number,
    pub churn_count: i64,
    pub moved_seconds: Number,
    pub schedule_churn_penalty: Number,
    pub schedule_move_penalty: Number,
    /// Present exactly for positive counts, including zero-weight penalties.
    pub penalties: [Option<Number>; PRESSURES],
    pub score: Number,
}

// The ground score folds the values of a small map in binary key order.
// Station calendar comes after both schedule terms. Product order differs.
use Pressure::*;
const BEFORE_SCHEDULE: [Pressure; PRESSURES - 1] = [
    CandidateDiff,
    CandidateRejection,
    ContactAllocation,
    ContactContentionResolution,
    ContactFilter,
    ContactIntent,
    LinkCapacity,
    OperationalReadiness,
    QualityGate,
    RefreshBudget,
    RefreshFreshness,
    ResourceFilter,
    ResourceProjection,
];

/// Score the ordered activities and deltas of one repair. Canceled or
/// suppressed deltas need no corresponding surviving activity. Supply counts
/// in [Pressure::ALL] order. Arithmetic starts at integer zero and promotes
/// to binary64 on mixed operations. No rounding or saturation on integer overflow.
pub fn terms(
    activities: &[Activity],
    actions: &[RepairAction],
    counts: [i64; PRESSURES],
    weights: Weights,
) -> Result<Terms, Error> {
    let activity_score = Number::sum(activities.iter().map(|a| a.score))?;
    let churn_count = actions
        .iter()
        .filter(|&&a| a != RepairAction::Unaffected)
        .count() as i64;
    let moved_seconds = Number::sum(activities.iter().map(|a| a.schedule_churn_s))?;
    let schedule_churn_penalty = Number::Integer(churn_count)
        .times(weights.churn)?
        .negative()?;
    let schedule_move_penalty = moved_seconds
        .times(weights.movement_per_second)?
        .negative()?;

    let mut penalties = [None; PRESSURES];
    for (slot, count) in penalties.iter_mut().zip(counts) {
        // Even an omitted, negative summary count can overflow.
        let penalty = Number::Integer(count).negative()?.times(weights.risk)?;
        *slot = (count > 0).then_some(penalty);
    }

    let score = Number::sum(
        std::iter::once(activity_score)
            .chain(
                BEFORE_SCHEDULE
                    .into_iter()
                    .filter_map(|key| penalties[key as usize]),
            )
            .chain([schedule_churn_penalty, schedule_move_penalty])
            .chain(penalties[StationCalendar as usize]),
    )?;
    Ok(Terms {
        activity_score,
        churn_count,
        moved_seconds,
        schedule_churn_penalty,
        schedule_move_penalty,
        penalties,
        score,
    })
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
};

#[cfg(test)]
mod tests {
    use super::*;
    use Number::{Float as F, Integer as I};
    use RepairAction::*;

    const W: Weights = Weights {
        churn: I(2),
        movement_per_second: I(3),
        risk: I(4),
    };

    #[test]
    fn distinct_counts_and_unpaired_actions() {
        let counts = std::array::from_fn(|i| i as i64 + 1);
        let t = terms(
            &[Activity {
                score: I(5),
                schedule_churn_s: I(7),
            }],
            &[Moved, Replaced, Canceled, Suppressed, Unaffected],
            counts,
            W,
        )
        .unwrap();
        assert_eq!(
            (t.activity_score, t.churn_count, t.moved_seconds),
            (I(5), 4, I(7))
        );
        assert_eq!(
            (t.schedule_churn_penalty, t.schedule_move_penalty),
            (I(-8), I(-21))
        );
        assert_eq!(t.penalties, counts.map(|n| Some(I(-4 * n))));
        assert_eq!(t.score, I(-444));
    }

    #[test]
    fn ordered_mixed_sums_and_signed_zero() {
        let a = [F(1e20), I(1), F(-1e20)].map(|score| Activity {
            score,
            schedule_churn_s: F(-0.0),
        });
        let mut counts = [0; PRESSURES];
        counts[0] = 1;
        counts[1] = -2;
        let t = terms(
            &a,
            &[],
            counts,
            Weights {
                churn: F(1.0),
                risk: F(0.0),
                ..W
            },
        )
        .unwrap();
        for n in [
            t.schedule_churn_penalty,
            t.schedule_move_penalty,
            t.penalties[0].unwrap(),
        ] {
            let F(value) = n else { panic!() };
            assert_eq!(value.to_bits(), (-0.0f64).to_bits());
        }
        assert_eq!(t.activity_score, F(0.0));
        assert!(t.penalties[1..].iter().all(Option::is_none));
    }

    #[test]
    fn score_follows_key_order_including_last_pressure() {
        let names: Vec<_> = BEFORE_SCHEDULE
            .iter()
            .map(|p| p.name())
            .chain([
                "schedule_churn_penalty",
                "schedule_move_penalty",
                StationCalendar.name(),
            ])
            .collect();
        assert!(names.windows(2).all(|p| p[0] < p[1]));
        let mut counts = [0; PRESSURES];
        counts[StationCalendar as usize] = 1;
        let t = terms(
            &[Activity {
                score: F(1e20),
                schedule_churn_s: I(0),
            }],
            &[Moved],
            counts,
            Weights {
                churn: F(1e20),
                ..W
            },
        )
        .unwrap();
        assert_eq!(t.score, F(-4.0));
    }

    #[test]
    fn checked_arithmetic_including_omitted_products() {
        let a = Activity {
            score: I(i64::MAX),
            schedule_churn_s: I(0),
        };
        assert_eq!(terms(&[a, a], &[], [0; PRESSURES], W), Err(Error::Overflow));
        assert_eq!(
            terms(
                &[],
                &[],
                [-2; PRESSURES],
                Weights {
                    risk: F(1e308),
                    ..W
                }
            ),
            Err(Error::NonFinite)
        );
        assert_eq!(
            terms(
                &[],
                &[],
                [0; PRESSURES],
                Weights {
                    churn: F(f64::NAN),
                    ..W
                }
            ),
            Err(Error::NonFinite)
        );
        assert_eq!(
            terms(
                &[],
                &[Moved],
                [0; PRESSURES],
                Weights {
                    churn: I(i64::MIN),
                    ..W
                }
            ),
            Err(Error::Overflow)
        );
    }
}
