//! Ordered mass and firing evidence for a ground maneuver budget.
//! Callers resolve provenance, chronology within each entry, and physical
//! identities. All deltas are m/s, masses kg, forces N and durations seconds.
#![forbid(unsafe_code)]
mod sizing;
pub use orbital_propulsion_system::{Balance, G0_M_S2, OperatingPoint, Vector3};
pub use sizing::{capacity_m_s, propellant_kg, shortfall_m_s};
use std::collections::BTreeSet;

#[derive(Clone, Copy, Debug)]
pub enum Measure {
    DeltaV(f64),
    Propellant(f64),
    Repeated { count: f64, each_m_s: f64 },
    Rate { m_s_per_year: f64, years: f64 },
}
#[derive(Clone, Copy, Debug)]
pub enum Margin {
    None,
    CountFactor(f64),
    DeltaVFraction(f64),
    PropellantFraction(f64),
}

#[derive(Clone, Copy, Debug)]
pub enum Cost {
    Allocation {
        measure: Measure,
        margin: Margin,
    },
    Impulse {
        key: usize,
        before_kg: f64,
        delta_v_m_s: f64,
    },
    Finite {
        key: usize,
        before_kg: f64,
        delta_v_m_s: f64,
        duration_s: f64,
    },
}

/// Repeated entry indices share a duty window. Mode indexes the mode slice.
#[derive(Clone, Copy, Debug)]
pub struct Demand {
    pub entry: usize,
    pub mode: usize,
    pub window_s: Option<f64>,
    pub cost: Cost,
}

/// An input error immediately after the supplied prefix. Only checks that
/// preceded the error in the original record are supplied here.
#[derive(Clone, Copy, Debug)]
pub struct Pending {
    pub entry: usize,
    pub key: Option<usize>,
    pub stale_mass_kg: Option<f64>,
}

/// The same physical index can have different ratings in different modes.
#[derive(Clone, Copy, Debug)]
pub struct Unit {
    pub index: usize,
    pub thrust_n: f64,
    pub minimum_impulse_ns: Option<f64>,
    pub max_firing_s: Option<f64>,
    pub qualified_impulse_ns: Option<f64>,
    pub max_duty_fraction: Option<f64>,
}
#[derive(Debug)]
pub struct Mode {
    pub point: OperatingPoint,
    pub units: Vec<Unit>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Failure {
    Limit,
    Exhausted {
        shortfall_kg: f64,
        shortfall_m_s: f64,
    },
}

impl core::fmt::Display for Failure {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Limit => f.write_str("maneuver limit exceeded"),
            Self::Exhausted {
                shortfall_kg,
                shortfall_m_s,
            } => write!(
                f,
                "propellant exhausted with a shortfall of {shortfall_kg} kg and {shortfall_m_s} m/s"
            ),
        }
    }
}

impl core::error::Error for Failure {}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    InvalidSystem,
    InvalidQuantity(usize),
    Duplicate(usize),
    Stale(usize),
    Pending(usize),
}
impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "budget replay: {self:?}")
    }
}
impl std::error::Error for Error {}

/// None means the rating was absent or inapplicable.
#[derive(Debug)]
pub struct Check {
    pub unit: usize,
    pub impulse_ns: f64,
    pub cumulative_ns: f64,
    pub minimum_impulse: Option<bool>,
    pub continuous_firing: Option<bool>,
    pub qualified_impulse: Option<bool>,
    pub duty_cycle: Option<bool>,
}
#[derive(Debug)]
pub struct Row {
    pub entry: usize,
    pub base_delta_v_m_s: f64,
    pub total_delta_v_m_s: f64,
    pub margin_delta_v_m_s: f64,
    pub required_kg: f64,
    pub margin_kg: f64,
    pub charged_kg: f64,
    pub duration_s: f64,
    pub mass_before_kg: f64,
    pub plan_mass_offset_kg: Option<f64>,
    pub after: Balance,
    pub checks: Vec<Check>,
    pub failure: Option<Failure>,
}

#[derive(Debug)]
pub struct Report {
    pub rows: Vec<Row>,
    pub balance: Balance,
    pub capacities_m_s: Vec<f64>,
    /// None for a unit with no accepted firing.
    pub impulses_ns: Vec<Option<f64>>,
}

fn guard(seen: &mut BTreeSet<usize>, mass: f64, pending: Pending) -> Result<(), Error> {
    if pending.key.is_some_and(|key| !seen.insert(key)) {
        return Err(Error::Duplicate(pending.entry));
    }
    if let Some(before) = pending.stale_mass_kg {
        if !before.is_finite() || before < 0. {
            return Err(Error::InvalidQuantity(pending.entry));
        }
        if (before - mass).abs() > 0.001_f64.max(mass * 1e-6) {
            return Err(Error::Stale(pending.entry));
        }
    }
    Ok(())
}

/// Replay a fresh or previously charged balance by value. Unit indices are
/// dense across modes. Exhaustion includes the refused row and stops without
/// debit. Limit violations are charged and do not stop the replay.
pub fn replay(
    mut balance: Balance,
    modes: &[Mode],
    demands: &[Demand],
    pending: Option<Pending>,
) -> Result<Report, Error> {
    let count = unit_count(modes)?;
    let mut impulses = vec![None; count];
    let mut seen = BTreeSet::new();
    let mut rows = Vec::new();
    let mut window_duration = 0.;
    let mut previous = None;
    let mut exhausted = false;
    for &Demand {
        entry,
        mode,
        window_s,
        cost,
    } in demands
    {
        let invalid = Error::InvalidQuantity(entry);
        let m = modes.get(mode).ok_or(Error::InvalidSystem)?;
        if window_s.is_some_and(|w| !w.is_finite() || w <= 0.)
            || previous.is_some_and(|i| entry < i)
        {
            return Err(invalid);
        }
        if previous != Some(entry) {
            window_duration = 0.;
            previous = Some(entry);
        }
        let mass = balance.mass_kg();
        let (key, before, actual) = match cost {
            Cost::Allocation { .. } => (None, None, false),
            Cost::Impulse { key, before_kg, .. } => (Some(key), Some(before_kg), false),
            Cost::Finite { key, before_kg, .. } => (Some(key), Some(before_kg), true),
        };
        guard(
            &mut seen,
            mass,
            Pending {
                entry,
                key,
                stale_mass_kg: before.filter(|_| actual),
            },
        )?;
        if before.is_some_and(|x| !x.is_finite() || x < 0.) {
            return Err(invalid);
        }
        let s = sizing::size(cost, m.point, mass).ok_or(invalid)?;
        let charge = balance.charge(s.required).map_err(|_| invalid)?;
        exhausted = charge.exhausted;
        let mut checks = Vec::new();
        let mut failure = None;
        if exhausted {
            let dv = shortfall_m_s(
                s.total,
                balance.usable_kg(),
                balance.floor_kg(),
                m.point.isp_s() * G0_M_S2,
                s.fraction,
                charge.shortfall_kg,
            )
            .ok_or(invalid)?;
            failure = Some(Failure::Exhausted {
                shortfall_kg: charge.shortfall_kg,
                shortfall_m_s: dv,
            });
        } else {
            window_duration += s.duration;
            if !window_duration.is_finite() {
                return Err(invalid);
            }
            checks.reserve(m.units.len());
            for unit in &m.units {
                let check = unit
                    .fire(
                        &mut impulses[unit.index],
                        s.duration,
                        actual,
                        window_duration,
                        window_s,
                    )
                    .ok_or(invalid)?;
                if check.failed() {
                    failure = Some(Failure::Limit);
                }
                checks.push(check);
            }
        }
        rows.push(Row {
            entry,
            base_delta_v_m_s: s.base,
            total_delta_v_m_s: s.total,
            margin_delta_v_m_s: s.total - s.base,
            required_kg: s.required,
            margin_kg: s.margin_kg,
            charged_kg: charge.charged_kg,
            duration_s: s.duration,
            mass_before_kg: mass,
            plan_mass_offset_kg: before.map(|b| mass - b),
            after: balance,
            checks,
            failure,
        });
        if exhausted {
            break;
        }
    }
    if !exhausted && let Some(p) = pending {
        guard(&mut seen, balance.mass_kg(), p)?;
        return Err(Error::Pending(p.entry));
    }
    let capacities_m_s = modes
        .iter()
        .map(|m| {
            capacity_m_s(
                balance.usable_kg(),
                balance.floor_kg(),
                m.point.isp_s() * G0_M_S2,
            )
            .ok_or(Error::InvalidSystem)
        })
        .collect::<Result<_, _>>()?;
    Ok(Report {
        rows,
        balance,
        capacities_m_s,
        impulses_ns: impulses,
    })
}

fn unit_count(modes: &[Mode]) -> Result<usize, Error> {
    let n: usize = modes.iter().map(|m| m.units.len()).sum();
    let mut count = 0;
    for mode in modes {
        let mut ids = BTreeSet::new();
        for u in &mode.units {
            if u.index >= n
                || !ids.insert(u.index)
                || !u.thrust_n.is_finite()
                || u.thrust_n <= 0.
                || [
                    u.minimum_impulse_ns,
                    u.max_firing_s,
                    u.qualified_impulse_ns,
                    u.max_duty_fraction,
                ]
                .into_iter()
                .flatten()
                .any(|x| !x.is_finite() || x < 0.)
            {
                return Err(Error::InvalidSystem);
            }
            count = count.max(u.index + 1);
        }
    }
    Ok(count)
}
impl Unit {
    fn fire(
        &self,
        total: &mut Option<f64>,
        duration: f64,
        actual: bool,
        window_duration: f64,
        window_s: Option<f64>,
    ) -> Option<Check> {
        let impulse = self.thrust_n * duration;
        let cumulative = (*total).unwrap_or(0.) + impulse;
        let allowance = window_s.zip(self.max_duty_fraction).map(|(w, f)| w * f);
        if !cumulative.is_finite() || allowance.is_some_and(|v| !v.is_finite()) {
            return None;
        }
        (*total) = Some(cumulative);
        let check = Check {
            unit: self.index,
            impulse_ns: impulse,
            cumulative_ns: cumulative,
            minimum_impulse: self
                .minimum_impulse_ns
                .filter(|_| actual)
                .map(|v| impulse >= v),
            continuous_firing: self.max_firing_s.filter(|_| actual).map(|v| duration <= v),
            qualified_impulse: self.qualified_impulse_ns.map(|v| cumulative <= v),
            duty_cycle: allowance.map(|v| window_duration <= v),
        };
        Some(check)
    }
}
impl Check {
    fn failed(&self) -> bool {
        [
            self.minimum_impulse,
            self.continuous_firing,
            self.qualified_impulse,
            self.duty_cycle,
        ]
        .contains(&Some(false))
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Failure>();
    check::<Error>();
};
