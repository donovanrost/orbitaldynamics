//! Sample articulated panels on a prescribed orbit. A returned enclosure
//! bounds pointing only. The caller decides whether to certify the remaining
//! energy or resume exact replay on the original mesh.
use orbital_attitude_articulation::{
    Drive, Step as Motion,
    enclosure::{Cone, Decline, Probe, Proof},
};
use orbital_attitude_phase::Phase;
use orbital_mission_analysis_mesh::{Mesh, midpoint};
use orbital_mission_analysis_power_balance::{State, Step, Store};
use orbital_mission_analysis_power_loop::{
    Error, Forcing, Generation, Interval, Replay, Span, Storage, supported_energy,
};
use orbital_mission_analysis_solar::orbit::{Rated, geometry};
use orbital_trajectory::{DiskRadii, Source};

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Tracking {
    pub ideal_j_m2: f64,
    pub achieved_j_m2: f64,
    pub travel_s: f64,
    pub lag_s: f64,
    pub singular_s: f64,
    pub commanded_s: f64,
    pub joint_limited_s: f64,
    pub peak_rate_deg_s: f64,
    pub peak_accel_deg_s2: f64,
}
impl Tracking {
    fn record(&mut self, m: Motion, flux: f64, dt: f64) {
        self.peak_rate_deg_s = self.peak_rate_deg_s.max(m.peak_rate_deg_s);
        self.peak_accel_deg_s2 = self.peak_accel_deg_s2.max(m.peak_accel_deg_s2);
        self.ideal_j_m2 += flux * m.ideal_cosine.max(0.) * dt;
        self.achieved_j_m2 += flux * m.cosine * dt;
        if m.travel {
            self.travel_s += dt
        }
        if m.lag {
            self.lag_s += dt
        }
        if m.singular {
            self.singular_s += dt
        }
        if m.commanded {
            self.commanded_s += dt
        }
        if m.lag || m.travel {
            self.joint_limited_s += dt
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Panel {
    pub drive: Drive,
    pub effective_area_m2: f64,
    pub tracking: Tracking,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refusal {
    PanelCount,
    Coverage,
    Skip,
    ProbeConflict,
    AuditCount,
}

impl core::fmt::Display for Refusal {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::PanelCount => f.write_str("invalid panel count"),
            Self::Coverage => f.write_str("insufficient panel coverage"),
            Self::Skip => f.write_str("invalid panel skip"),
            Self::ProbeConflict => f.write_str("conflicting probes"),
            Self::AuditCount => f.write_str("invalid audit count"),
        }
    }
}

impl core::error::Error for Refusal {}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stop {
    EpochResolution,
    Geometry,
    Rotation,
    Enclosure { panel: usize },
    Conversion,
    BatteryCheck,
}

impl core::fmt::Display for Stop {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::EpochResolution => f.write_str("insufficient epoch resolution"),
            Self::Geometry => f.write_str("invalid panel geometry"),
            Self::Rotation => f.write_str("panel rotation failed"),
            Self::Enclosure { panel } => write!(f, "enclosure failed for panel {panel}"),
            Self::Conversion => f.write_str("power conversion failed"),
            Self::BatteryCheck => f.write_str("battery check failed"),
        }
    }
}

impl core::error::Error for Stop {}

#[derive(Clone, Debug, PartialEq)]
pub enum Outcome {
    Exact,
    Declined(Decline),
    Transient,
    Unresolved,
    Enclosed(Vec<Proof>),
}

#[derive(Debug)]
pub struct Prefix {
    pub panels: Vec<Panel>,
    pub battery: State,
    /// Intervals accepted in this call. Add to the incoming skip to resume.
    pub accepted: usize,
    pub stop: Option<Stop>,
    pub outcome: Outcome,
}

#[derive(Clone, Copy)]
pub struct Model<'a> {
    pub source: &'a Source<'a>,
    pub radii: DiskRadii,
    pub rated: Rated,
    /// None for inertial mounts, otherwise body to inertial.
    pub phase: Option<Phase>,
    pub store: Store,
    pub load_w: f64,
    pub phase_w: f64,
}
#[derive(Default, Clone, Copy)]
pub struct Options<'a> {
    pub skip: usize,
    /// A failed cone construction declines the shortcut and runs exact ticks.
    pub cone: Option<Result<Cone, Decline>>,
    pub audit: Option<&'a [Proof]>,
}

struct Generator<'a> {
    model: Model<'a>,
    panels: Vec<Panel>,
    pending: Vec<Panel>,
    audit: Option<&'a [Proof]>,
}

impl Generation<()> for Generator<'_> {
    type Reading = f64;
    type Error = Stop;
    #[inline]
    fn generate(&mut self, span: Span, _: &()) -> Result<f64, Stop> {
        let m = &self.model;
        let t = span.midpoint_s;
        let (_, g) = geometry(m.source, t, m.radii).ok_or(Stop::Geometry)?;
        let fraction = g.visible();
        let flux = m.rated.irradiance.at(g.range);
        let rotation = m
            .phase
            .map(|p| p.rotation_at(t))
            .transpose()
            .map_err(|_| Stop::Rotation)?;
        let mut total = 0.;
        let dt = span.duration_s();
        for (i, (prev, panel)) in self.panels.iter().zip(&mut self.pending).enumerate() {
            *panel = *prev;
            let step = panel.drive.advance_in_place(rotation, g.ray, dt);
            if !panel.drive.axes().is_empty() {
                panel.tracking.record(step, flux * fraction, dt)
            }
            if self
                .audit
                .is_some_and(|rows| !rows[i].verify(&panel.drive, step.cosine))
            {
                return Err(Stop::Enclosure { panel: i });
            }
            total += m
                .rated
                .bus
                .panel(fraction, flux * step.cosine, panel.effective_area_m2);
        }
        m.rated.bus.deliver(total).ok_or(Stop::Conversion)
    }
    fn watts(w: &f64) -> f64 {
        *w
    }
    fn commit(&mut self, _: Span, _: &f64) {
        std::mem::swap(&mut self.panels, &mut self.pending)
    }
}

struct Supported(Store);
impl Storage for Supported {
    type State = State;
    type Step = Step;
    type Error = ();
    type Evidence = ();
    #[inline]
    fn step(&self, state: State, f: Forcing) -> Result<Step, ()> {
        supported_energy(
            self.0,
            state,
            f.net_w().ok_or(())?,
            f.span.duration_s(),
            false,
        )
        .ok_or(())
    }
    fn state(step: &Step) -> State {
        step.state
    }
}

fn stop(e: Error<Stop, ()>) -> Stop {
    match e {
        Error::Timeline | Error::EpochResolution => Stop::EpochResolution,
        Error::Generation(reason) => reason,
        Error::Storage(()) => Stop::BatteryCheck,
    }
}

impl Model<'_> {
    /// Check admission before preparing individual drives.
    pub fn check_span(&self, count: usize, start_s: f64, stop_s: f64) -> Result<(), Refusal> {
        if !(1..=32).contains(&count) {
            return Err(Refusal::PanelCount);
        }
        if start_s < self.source.first() || stop_s > self.source.last() {
            return Err(Refusal::Coverage);
        }
        Ok(())
    }
    /// Consume prepared panels in order. The observer sees accepted rows only.
    /// A stopped prefix retains the last accepted drive, tracking and battery
    /// state. A declined probe continues exact sampling in this same call.
    pub fn replay(
        &self,
        mesh: &Mesh,
        panels: Vec<Panel>,
        initial: State,
        options: Options<'_>,
        mut accepted: impl FnMut(Span, f64, &Step),
    ) -> Result<Prefix, Refusal> {
        let times = mesh.epochs();
        let end = times[times.len() - 1];
        self.check_span(panels.len(), times[0], end)?;
        let Options { skip, cone, audit } = options;
        let remaining = times
            .get(skip..)
            .filter(|t| !t.is_empty())
            .ok_or(Refusal::Skip)?;
        if cone.is_some() && (self.phase.is_some() || skip != 0 || audit.is_some()) {
            return Err(Refusal::ProbeConflict);
        }
        if audit.is_some_and(|a| a.len() != panels.len()) {
            return Err(Refusal::AuditCount);
        }
        let mut outcome = Outcome::Exact;
        let mut probes = None;
        if let Some(c) = cone {
            match c.and_then(|cone| {
                panels
                    .iter()
                    .map(|p| Probe::new(&p.drive, cone, times.len()))
                    .collect::<Result<Vec<_>, _>>()
            }) {
                Ok(p) => {
                    probes = Some(p);
                    outcome = Outcome::Transient
                }
                Err(reason) => outcome = Outcome::Declined(reason),
            }
        }
        let mut generator = Generator {
            model: *self,
            pending: panels.clone(),
            panels,
            audit,
        };
        let storage = Supported(self.store);
        let mut replay = Replay::new(&storage, initial);
        let mut refusal = None;
        for (i, w) in remaining.windows(2).enumerate() {
            let row = Interval {
                start_s: w[0],
                end_s: w[1],
                input: (),
                load_w: Some(self.load_w),
                phase_w: Some(self.phase_w),
                temperature_k: None,
            };
            let (span, watts, step) = match replay.propose(&mut generator, &row) {
                Ok(candidate) => {
                    let span = candidate.span();
                    let (watts, step) = candidate.commit();
                    (span, watts, step)
                }
                Err(e) => {
                    refusal = Some(stop(e));
                    break;
                }
            };
            accepted(span, watts, &step);
            if w[1] < end
                && probes.as_ref().is_some_and(|p| {
                    p.iter()
                        .zip(&generator.panels)
                        .all(|(probe, panel)| probe.entered(&panel.drive))
                })
            {
                // Mandatory edges may be adjacent floats. Keep sampling until the
                // first unresolvable interval rather than certifying across it.
                if remaining[i + 1..]
                    .windows(2)
                    .all(|w| midpoint(w[0], w[1]).is_some())
                {
                    outcome =
                        Outcome::Enclosed(probes.into_iter().flatten().map(|p| p.proof).collect());
                    break;
                }
                outcome = Outcome::Unresolved;
                probes = None;
            }
        }
        let progress = replay.progress();
        Ok(Prefix {
            panels: generator.panels,
            battery: progress.state,
            accepted: progress.completed,
            stop: refusal,
            outcome,
        })
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Refusal>();
    check::<Stop>();
};

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn duplicate_uniform_ticks_and_midpoint_failures_have_the_same_handback() {
        for e in [Error::Timeline, Error::EpochResolution] {
            assert_eq!(stop(e), Stop::EpochResolution);
        }
        assert_eq!(stop(Error::Storage(())), Stop::BatteryCheck);
        for s in [
            Stop::Geometry,
            Stop::Rotation,
            Stop::Conversion,
            Stop::Enclosure { panel: 3 },
        ] {
            assert_eq!(stop(Error::Generation(s)), s);
        }
    }

    #[test]
    fn coincident_travel_and_lag_charge_limited_time_once() {
        let mut t = Tracking::default();
        t.record(
            Motion {
                travel: true,
                lag: true,
                cosine: 0.25,
                ideal_cosine: 0.75,
                ..Motion::default()
            },
            100.,
            2.,
        );
        assert_eq!((t.ideal_j_m2, t.achieved_j_m2), (150., 50.));
        assert_eq!((t.travel_s, t.lag_s, t.joint_limited_s), (2., 2., 2.));
    }
}
