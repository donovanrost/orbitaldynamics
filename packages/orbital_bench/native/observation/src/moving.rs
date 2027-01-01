//! A separate recorded experiment. Only the plan constructor selects a scenario.
//! No simulator state, future receiver measurements or tracking overrides.
use super::{END, IntegrationError, Observation, Output, SECOND, Tick, Tracking, guidance::*};
use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Reference, Vector3};
type Q = [f64; 4];
type V = [f64; 3];
use tag::{Scenario, ScenarioEpoch};

use super::source::Source;
use nav::{
    correlated::{Augmented, Receiver},
    gravity::{Cache, Field},
};
const DEG: f64 = core::f64::consts::PI / 180.;
const MICRO: f64 = DEG / 1e6;
const LAST: u64 = END as u64 * SECOND;
const MINUTE: u64 = 60 * SECOND;
const TRACKING_LIMIT: u64 = 45_000;
const KNOWLEDGE_LIMIT: u64 = 100;
const ID: Q = [1., 0., 0., 0.];

#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Case {
    Nominal,
    Acquisition,
    Correction,
    Pose,
    Rate,
    Cone,
    Outage,
    Late,
    EarlyGate,
    MissingFirst,
    RejectedSecond,
    MissingAtJoin,
    LateOutage,
}
pub const CASES: [Case; 13] = [
    Case::Nominal,
    Case::Acquisition,
    Case::Correction,
    Case::Pose,
    Case::Rate,
    Case::Cone,
    Case::Outage,
    Case::Late,
    Case::EarlyGate,
    Case::MissingFirst,
    Case::RejectedSecond,
    Case::MissingAtJoin,
    Case::LateOutage,
];

impl Case {
    pub fn acquisition(self) -> usize {
        match self {
            Self::Late
            | Self::MissingFirst
            | Self::RejectedSecond
            | Self::MissingAtJoin
            | Self::LateOutage => 180,
            _ => 120,
        }
    }

    fn gated(self) -> bool {
        matches!(
            self,
            Self::Late
                | Self::EarlyGate
                | Self::MissingFirst
                | Self::RejectedSecond
                | Self::MissingAtJoin
                | Self::LateOutage
        )
    }

    pub fn receives(self, second: usize) -> bool {
        match self {
            Self::Outage | Self::LateOutage => false,
            Self::MissingFirst => second != 60,
            Self::MissingAtJoin => second != 180,
            _ => true,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Refusal {
    Orbit = 1,
    Expired,
    Domain,
    Clearance,
    Join,
    Limit,
    Reference,
    Unconverged,
    Actuator,
}

impl core::fmt::Display for Refusal {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Orbit => f.write_str("orbit unavailable"),
            Self::Expired => f.write_str("estimate expired"),
            Self::Domain => f.write_str("outside the supported domain"),
            Self::Clearance => f.write_str("insufficient clearance"),
            Self::Join => f.write_str("invalid trajectory join"),
            Self::Limit => f.write_str("motion limit exceeded"),
            Self::Reference => f.write_str("invalid reference"),
            Self::Unconverged => f.write_str("solution did not converge"),
            Self::Actuator => f.write_str("actuator constraints violated"),
        }
    }
}

impl core::error::Error for Refusal {}

pub struct Plan<S> {
    acquisition: u64,
    gated: bool,
    field: bool,
    table: Table<S>,
    cleared: [(V, V); 5],
    epoch: ScenarioEpoch,
    cone: V,
    radius: f64,
    refused: Option<Refusal>,
}

fn sub(a: V, b: V) -> V {
    add(a, scale(b, -1.))
}
fn rotation(axis: V, angle: f64) -> Q {
    let (s, c) = sin_cos(angle / 2.);
    let [x, y, z] = scale(axis, s);
    [c, x, y, z]
}
fn inverse(q: Q) -> Q {
    Quaternion(q).conjugate().0
}
fn rotate(q: Q, [x, y, z]: V) -> V {
    let [_, a, b, c] = product(product(q, [0., x, y, z]), inverse(q));
    [a, b, c]
}
fn distance<S: nav::Sqrt>(a: Q, b: Q) -> f64 {
    let [w, x, y, z] = product(a, inverse(b));
    2. * norm::<S>([x, y, z]) / w.abs()
}

fn orbit<S: nav::Sqrt>(
    n: &nav::Navigator<S, impl nav::Perturbation>,
    epoch: ScenarioEpoch,
    t: u64,
) -> Result<Orbit, Refusal> {
    let gps = epoch.0.0.checked_add_unsigned(t).ok_or(Refusal::Orbit)?;
    let k = n.kinematics(gps).map_err(|e| {
        if e == nav::Unusable::Expired {
            Refusal::Expired
        } else {
            Refusal::Orbit
        }
    })?;
    Ok(Orbit {
        tag: epoch.map(k.tag).ok_or(Refusal::Orbit)?,
        r: k.r,
        v: k.v,
        a: Some(k.a),
        j: Some(k.j),
    })
}

// Inside this smaller box a second of travel (<8.3 km), acceleration
// (<.01 km/s²) and basis rotation (<.0014 rad) stay in the registered box.
fn domain<S: nav::Sqrt>(o: &Orbit, field: bool) -> bool {
    let r = norm::<S>(o.r);
    let u = dot(o.r, o.v) / r;
    let v = norm::<S>(o.v);
    let b = S::sqrt(v * v - u * u);
    (6610. ..=if field { 7290. } else { 6990. }).contains(&r)
        && (7.03..=8.17).contains(&b)
        && u.abs() <= 0.17
        && v < 8.28
}

impl<S: nav::Sqrt> Plan<S> {
    pub fn new(prior: &nav::Prior, case: Case) -> Result<Self, Refusal> {
        Self::build(prior, case, nav::Navigator::<S>::gnss_minute(), false)
    }
    #[inline(never)]
    fn build(
        prior: &nav::Prior,
        case: Case,
        mut predictor: nav::Navigator<S, impl nav::Perturbation>,
        field: bool,
    ) -> Result<Self, Refusal> {
        let epoch = ScenarioEpoch(tag::Gps(prior.tag));
        let mut start = *prior;
        let mut cleared = [([0.; 3], [0.; 3]); 5];
        let mut endpoint = None;
        let acquisition = if field && case != Case::EarlyGate {
            3 * MINUTE
        } else {
            case.acquisition() as u64 * SECOND
        };
        // Restart each independent planning segment from the previous prediction.
        // These geometric predictions never refresh the live navigation tag.
        for minute in 1..=6 {
            predictor.initialize(&start).map_err(|_| Refusal::Orbit)?;
            let t = minute * MINUTE;
            let o = orbit(&predictor, epoch, t)?;
            if minute >= 2 {
                cleared[minute as usize - 2] = (o.r, o.v);
            }
            if t == acquisition {
                endpoint =
                    Some(nadir::<S>(Scenario(t), Some(&o), ID).map_err(|_| Refusal::Reference)?);
            }
            start.tag = epoch.0.0.checked_add_unsigned(t).ok_or(Refusal::Orbit)?;
            start.last_accepted = start.tag;
            start.state[..3].copy_from_slice(&o.r);
            start.state[3..].copy_from_slice(&o.v);
        }
        let mut end = endpoint.ok_or(Refusal::Orbit)?;
        let axis = [1. / 3., 2. / 3., -2. / 3.];
        match case {
            Case::Acquisition => cleared[(acquisition / MINUTE - 2) as usize].0[0] += 1.,
            Case::Correction => cleared[4].0[0] += 1.,
            Case::Pose => {
                end.attitude = Quaternion(product(rotation(axis, 0.02 * DEG), end.attitude.0))
            }
            Case::Rate => {
                let mut rate = end.rate_inertial_rad_s.vector();
                rate.0[0] += 20. * MICRO;
                end.rate_inertial_rad_s = RadPerSec::new(rate);
            }
            _ => {}
        }
        let speed = norm::<S>(end.rate_inertial_rad_s.vector().0);
        let ramp = product(
            rotation(
                scale(end.rate_inertial_rad_s.vector().0, 1. / speed),
                -speed / 2.,
            ),
            end.attitude.0,
        );
        let pose = |deg: f64| product(rotation(axis, (deg - 30.) * DEG), ramp);
        let hold = pose(0.);
        let phase = |start, end, attitude, rate, acceleration| Command {
            start,
            end,
            initial: Reference {
                attitude: Quaternion(attitude),
                rate_inertial_rad_s: RadPerSec::new(Vector3(rate)),
                acceleration_inertial_rad_s2: RadPerSec2::new(Vector3(acceleration)),
            },
        };
        let zero = [0.; 3];
        let w = scale(axis, DEG);
        let commands = [
            phase(0., 10., hold, zero, scale(w, 0.1)),
            phase(10., 30., pose(5.), w, zero),
            phase(30., 40., pose(25.), w, scale(w, -0.1)),
            phase(40., 59., ramp, zero, zero),
            phase(59., 60., ramp, zero, end.rate_inertial_rad_s.vector().0),
        ];
        if commands
            .iter()
            .any(|c| c.start % 1. != 0. || c.end % 1. != 0.)
        {
            return Err(Refusal::Join);
        }
        let table = Table::load(
            Header {
                version: 1,
                frame: 1,
                times: [0, acquisition - MINUTE, acquisition, LAST],
                clearance: [0, LAST],
                mount: ID,
                hold,
                speed: DEG,
                accel: DEG / 10.,
            },
            &commands,
        )
        .map_err(|_| Refusal::Join)?;
        let (cone, radius) = if case == Case::Cone {
            predictor.initialize(&start).map_err(|_| Refusal::Orbit)?;
            let r = orbit(&predictor, epoch, 365 * SECOND + SECOND / 2)?.r;
            (scale(r, -1. / norm::<S>(r)), 0.005 * DEG)
        } else {
            ([1., 0., 0.], 10. * DEG)
        };
        Ok(Self {
            acquisition,
            gated: field || case.gated(),
            field,
            table,
            cleared,
            epoch,
            cone,
            radius,
            refused: None,
        })
    }

    pub fn cone(&self) -> (V, f64) {
        (self.cone, self.radius)
    }
    pub fn initial_pose(&self) -> Q {
        product(
            self.table.sample(Scenario(0), None).row.unwrap().attitude.0,
            rotation([0., 0., 1.], 0.04),
        )
    }

    pub fn reference(
        &self,
        n: &nav::Navigator<S, impl nav::Perturbation>,
        t: u64,
    ) -> Result<Reference, Refusal> {
        self.checked(n, t, 0.)
    }

    fn checked(
        &self,
        n: &nav::Navigator<S, impl nav::Perturbation>,
        t: u64,
        margin: f64,
    ) -> Result<Reference, Refusal> {
        if let Some(reason) = self.refused {
            return Err(reason);
        }
        if t > LAST {
            return Err(Refusal::Reference);
        }
        let o = if t >= self.acquisition {
            let o = orbit(n, self.epoch, t)?;
            if !domain::<S>(&o, self.field) {
                return Err(Refusal::Domain);
            }
            if t.is_multiple_of(MINUTE) {
                let (r, v) = self.cleared[(t / MINUTE - 2) as usize];
                if norm::<S>(sub(o.r, r)) > 0.25 || norm::<S>(sub(o.v, v)) > 0.001 {
                    return Err(Refusal::Clearance);
                }
            }
            Some(o)
        } else {
            None
        };
        let row = self
            .table
            .sample(Scenario(t), o.as_ref())
            .row
            .map_err(|_| Refusal::Reference)?;
        if t == self.acquisition {
            let left = self.table.phase(4, 60.).ok_or(Refusal::Join)?;
            if distance::<S>(left.attitude.0, row.attitude.0) > 0.01 * DEG
                || norm::<S>(sub(
                    left.rate_inertial_rad_s.vector().0,
                    row.rate_inertial_rad_s.vector().0,
                )) > 5. * MICRO
            {
                return Err(Refusal::Join);
            }
        }
        if t >= self.acquisition
            && (norm::<S>(row.rate_inertial_rad_s.vector().0) > 0.0014
                || norm::<S>(row.acceleration_inertial_rad_s2.vector().0) > 10. * MICRO)
        {
            return Err(Refusal::Limit);
        }
        let travel = if t == LAST || t < self.acquisition - MINUTE {
            0.
        } else if t < self.acquisition {
            DEG
        } else {
            0.0014
        };
        // Chord length is a lower bound on angular distance.
        if norm::<S>(sub(rotate(row.attitude.0, [0., 0., 1.]), self.cone))
            <= self.radius + travel + MICRO + margin
        {
            return Err(Refusal::Clearance);
        }
        Ok(row)
    }
}

pub struct Sample {
    pub reference: Result<Reference, Refusal>,
    pub output: Output,
    pub evidence: Option<[u64; 3]>,
}

pub struct Walk<S: nav::Sqrt, N: Source<S> = nav::Navigator<S>> {
    sim: Observation<S, N>,
    plan: Plan<S>,
    load: Option<u16>,
}

impl<S: nav::Sqrt> Walk<S> {
    pub fn new(prior: &nav::Prior, case: Case) -> Result<Self, IntegrationError> {
        let plan = Plan::new(prior, case).map_err(|_| IntegrationError::Prior)?;
        let sim = Observation::new(plan.epoch, prior, super::monitor::Precision::Like)?;
        Ok(Self {
            plan,
            sim,
            load: None,
        })
    }
}
pub type FieldWalk<'a, S> = Walk<S, Augmented<S, Cache<'a>>>;
impl<'a, S: nav::Sqrt> FieldWalk<'a, S> {
    pub fn field(
        tag: i64,
        state: nav::State,
        receiver: Receiver,
        field: &'a Field<'a>,
        case: Case,
    ) -> Result<Self, IntegrationError> {
        Self::configured(tag, state, receiver, field, case, None)
    }
    /// A declared ceiling in micro-newton metres selects the known
    /// diagonal vehicle, bounded wheel feedback and latched monitor.
    pub fn configured(
        tag: i64,
        state: nav::State,
        receiver: Receiver,
        field: &'a Field<'a>,
        case: Case,
        load: Option<u16>,
    ) -> Result<Self, IntegrationError> {
        if load.is_some_and(|x| x > 360) {
            return Err(IntegrationError::Prior);
        }
        use nav::Perturbation;
        let cache = Cache::new(field);
        if cache.elapsed(tag) != Some(0) || tag.checked_add(31 * nav::MINUTE).is_none() {
            return Err(IntegrationError::Prior);
        }

        let orbit = Augmented::configured(tag, state, receiver, true, cache)
            .map_err(|_| IntegrationError::Prior)?;
        let prior = &orbit.navigator().estimate().unwrap().orbit;
        let plan = Plan::build(prior, case, nav::Navigator::candidate(cache, true), true)
            .map_err(|_| IntegrationError::Prior)?;
        let sim = Observation::configured(
            plan.epoch,
            orbit,
            super::monitor::Precision::Like,
            if load.is_some() {
                [4., 5., 6.]
            } else {
                [5.; 3]
            },
        )?;
        Ok(Self { plan, sim, load })
    }

    /// Acquisition-only trial. Skip the plant and all non-correction ticks.
    pub fn acquisition_prediction(
        mut self,
        fixes: [Option<&nav::State>; 2],
    ) -> Result<Reference, Refusal> {
        if self.sim.next != 0 || self.plan.acquisition != 3 * MINUTE || !self.sim.orbit.bounded() {
            return Err(Refusal::Domain);
        }

        for (i, fix) in fixes.into_iter().enumerate() {
            let gps = self.plan.epoch.0.0 + (i as i64 + 1) * nav::MINUTE;
            self.sim.orbit.update(gps, fix, &mut self.sim.scratch);
            if !self.sim.orbit.bounded() {
                return Err(Refusal::Domain);
            }
        }
        self.left_acquisition()
    }
}
impl<S: nav::Sqrt, N: Source<S>> Walk<S, N> {
    fn short(&self) -> bool {
        self.plan.gated && self.navigator().estimate().unwrap().accepted < 2
    }
    pub fn left_acquisition(&self) -> Result<Reference, Refusal> {
        if self.short() {
            return Err(Refusal::Unconverged);
        }
        self.plan.reference(self.navigator(), self.plan.acquisition)
    }
    pub fn plan(&self) -> &Plan<S> {
        &self.plan
    }
    pub fn navigator(&self) -> &nav::Navigator<S, N::Model> {
        self.sim.orbit.nav()
    }

    #[inline(never)]
    pub fn evidence(&self, t: &Tick, f: &shadow::Frame) -> Option<[u64; 3]> {
        use shadow::layout::*;
        let word = |i: usize| u64::from_le_bytes(f[i..i + 8].try_into().unwrap());
        if word(HI) != t.now
            || word(DURATION) != 10 * SECOND
            || word(TRACKING) != TRACKING_LIMIT
            || word(POINTING) != KNOWLEDGE_LIMIT
        {
            return None;
        }
        let end = t.now.checked_add(word(DURATION))?;
        if !collection(self.plan.acquisition, t.now, end) {
            return None;
        }
        for now in (t.now..=end).step_by(SECOND as usize) {
            self.plan
                .checked(self.navigator(), now, TRACKING_LIMIT as f64 * MICRO)
                .ok()?;
        }
        envelope::<S>(t, self.load)
    }

    pub fn step(
        &mut self,
        input: &Tick,
        fix: Option<&N::Fix>,
        frame: Option<&mut shadow::Frame>,
    ) -> Result<Sample, IntegrationError> {
        // The same-tick correction must not qualify its own acquisition.
        let short = input.now == self.plan.acquisition && self.short();
        // Recheck the prediction against the cleared plan before replacing
        // its cache. Only the post-update reference reaches control.
        let left_failure = if self.plan.field
            && !short
            && input.now >= self.plan.acquisition
            && input.now.is_multiple_of(MINUTE)
        {
            self.plan.reference(self.navigator(), input.now).err()
        } else {
            None
        };
        let navigation = self.sim.navigate(input, fix, false)?;
        let indications = self.sim.monitor.sample(input);
        if self.load.is_some() && indications.alarm[0] != 0 {
            self.plan.refused.get_or_insert(Refusal::Actuator);
        }
        if let Some(reason) = left_failure {
            self.plan.refused.get_or_insert(reason);
        }
        if navigation.is_some() && !self.sim.orbit.bounded() {
            self.plan.refused.get_or_insert(Refusal::Domain);
        }
        if short {
            self.plan.refused.get_or_insert(Refusal::Unconverged);
        }
        let reference = self.plan.reference(self.navigator(), input.now);
        if let Err(reason) = reference {
            self.plan.refused = Some(reason)
        }
        // Only assessments need a complete tick with the generated row.
        let evidence = match (&reference, frame.as_deref()) {
            (Ok(row), Some(f)) => self.evidence(
                &Tick {
                    reference: *row,
                    ..*input
                },
                f,
            ),
            _ => None,
        };
        let output = self.sim.finish(
            input,
            navigation,
            frame,
            Tracking::Moving(evidence),
            reference.as_ref().ok(),
            indications,
        )?;
        Ok(Sample {
            reference,
            output,
            evidence,
        })
    }
}

// One microdegree of padding dominates the binary64 error of the two
// unit quaternion products and rate subtraction in the admitted domain.
fn upper(x: f64) -> Option<u64> {
    if !x.is_finite() || x < 0. {
        return None;
    }
    ((x * 57_295_780.).next_up() as u64).checked_add(2)
}

fn envelope<S: nav::Sqrt>(t: &Tick, load: Option<u16>) -> Option<[u64; 3]> {
    let f = t.feedback?;
    let q = t.estimate.attitude;
    let w = t.estimate.body_rate;
    let r = t.reference;
    if !f.valid
        || f.sample != t.now
        || f.arrival != t.now
        || t.bound_udeg != 50
        || t.attitude.sample.0 != t.now
        || !t.attitude.covers(Scenario(t.now))
        || !unit(q.0)
        || !unit(r.attitude.0)
        || !w.0.iter().chain(&f.value).all(|x| x.is_finite())
        || norm::<S>(w.0) > 0.002
    {
        return None;
    }
    let [x, y, z, u] = f.value;

    let e = upper(distance::<S>(q.0, r.attitude.0))?;
    let relative = sub(w.0, rotate(inverse(q.0), r.rate_inertial_rad_s.vector().0));
    // W includes one µdeg per second for the numerical attitude reset.
    let speed = upper(norm::<S>(relative))?.checked_add(12)?;
    if let Some(cap) = load {
        let h = rotate(q.0, [4. * w.0[0] + x, 5. * w.0[1] + y, 6. * w.0[2] + z + u]);
        return disturbed::<S>(e, speed, h, r.rate_inertial_rad_s.vector().0, cap);
    }
    if norm::<S>(add(scale(w.0, 5.), [x, y, z + u])) > 1.99999e-6 {
        return None;
    }
    let mut x = e.checked_add(50)?;
    let mut v = speed;
    let mut a = 0;
    for _ in 0..10 {
        // Two reference acceleration caps, gyro and roundoff, then rate reset.
        a = x
            .checked_add(50)?
            .div_ceil(100)
            .checked_add(v.checked_add(11)?.checked_mul(162)?.div_ceil(1000))?
            .checked_add(23)?;
        x = x.checked_add(v)?.checked_add(a.div_ceil(2))?;
        v = v.checked_add(a)?;
        if v.checked_add(11 + 80215)? >= 114590 {
            return None;
        }
    }
    Some([e, speed, a])
}

// See disturbed_nadir.md. Integrating diagonal attenuation makes
// the true damping contribution non-expansive at every partial hold.
fn disturbed<S: nav::Sqrt>(e: u64, speed: u64, h: V, r: V, cap: u16) -> Option<[u64; 3]> {
    let m = norm::<S>(h);
    if !(0.0..=0.25).contains(&m) || e > TRACKING_LIMIT || speed >= 114590 {
        return None;
    }
    let torque = f64::from(cap) * 1e-6;
    let uncertainty = 0.0005 + 10. * torque;
    let half = (m + uncertainty) / 2.;
    let b = 0.0014 + half;
    let gyro = (norm::<S>(cross(r, h)) / MICRO + 110. * m + 0.0014 * uncertainty / MICRO) / 2.;
    let fixed = 0.16 * 11. + 24. + torque / (4. * MICRO) + gyro + 11. * half;
    let mut x = e + 50;
    let mut v = speed;
    let mut a = 0;
    for _ in 0..10 {
        let growth =
            (0.01 * (x + 50) as f64 + 0.002 * (v + 11) as f64 + fixed + b * v as f64) / (1. - b);
        // Outward padding exceeds binary64 error in this bounded domain.
        a = (growth + 1e-8) as u64 + 1;
        if v + a + 80215 + 11 >= 114590 {
            return None;
        }
        x += v + a.div_ceil(2);
        v += a;
    }
    Some([e, speed, a])
}

fn collection(acquisition: u64, start: u64, end: u64) -> bool {
    start >= acquisition && end <= LAST && start / MINUTE == end / MINUTE
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Feedback, tracking};
    use tag::{Quality, Source, TagV1};
    struct Host;
    impl nav::Sqrt for Host {
        fn sqrt(x: f64) -> f64 {
            x.sqrt()
        }
    }
    #[test]
    fn no_future_join_or_uncovered_endpoint() {
        assert!(collection(3 * MINUTE, 300 * SECOND, 310 * SECOND));
        assert!(collection(3 * MINUTE, 360 * SECOND, LAST));
        assert!(!collection(3 * MINUTE, 350 * SECOND, 360 * SECOND));
        assert!(!collection(3 * MINUTE, 351 * SECOND, 361 * SECOND));
        assert!(!collection(3 * MINUTE, 361 * SECOND, LAST + 1));
    }

    #[test]
    fn unsupported_evidence() {
        let mut t = Tick {
            now: SECOND,
            attitude: TagV1 {
                source: Source::ReferenceStandIn,
                quality: Quality::Valid,
                sample: Scenario(SECOND),
                valid_through: Scenario(SECOND),
            },
            arrival: SECOND,
            bound_udeg: 50,
            estimate: control::Estimate {
                attitude: Quaternion(ID),
                body_rate: Vector3([0.001, 0., 0.]),
            },
            feedback: Some(Feedback {
                sample: SECOND,
                arrival: SECOND,
                valid: true,
                value: [-0.005, 0., 0., 0.],
            }),
            rotor: None,
            drive: None,
            missed: false,
            reference: Reference {
                attitude: Quaternion(ID),
                rate_inertial_rad_s: RadPerSec::new(Vector3([0.001, 0., 0.])),
                acceleration_inertial_rad_s2: RadPerSec2::new(Vector3([0., 1e-8, 0.])),
            },
        };
        let good = envelope::<Host>(&t, None).unwrap();
        assert_eq!(
            tracking::evidence::<Host>(&t, SECOND, 10 * SECOND, None),
            None
        );
        t.estimate.attitude = Quaternion(ID.map(|x| -x));
        assert_eq!(envelope::<Host>(&t, None), Some(good));
        // Keep measured momentum zero while crossing the body-rate limit.
        let mut fast = t;
        fast.estimate.body_rate.0[0] = 0.002_f64.next_up();
        fast.feedback.as_mut().unwrap().value[0] = -5. * fast.estimate.body_rate.0[0];
        fast.reference.rate_inertial_rad_s = RadPerSec::new(fast.estimate.body_rate);
        assert!(envelope::<Host>(&fast, None).is_none());

        // Adjacent initial W values straddle the continuation guard on
        // the tenth hold (114587 and 114595 including the reference).
        let mut edge = t;
        let mut rate = edge.reference.rate_inertial_rad_s.vector();
        rate.0[0] = 0.001 - 5916. * MICRO;
        edge.reference.rate_inertial_rad_s = RadPerSec::new(rate);
        assert_eq!(envelope::<Host>(&edge, None).unwrap()[1], 5930);
        rate.0[0] -= MICRO;
        edge.reference.rate_inertial_rad_s = RadPerSec::new(rate);
        assert!(envelope::<Host>(&edge, None).is_none());
        // Finite near-half-turn ratio overflows the integer conversion.
        edge = t;
        edge.estimate.attitude = Quaternion([1e-20, 1., 0., 0.]);
        assert!(envelope::<Host>(&edge, None).is_none());

        let saved = t;
        for change in [
            |t: &mut Tick| t.feedback.as_mut().unwrap().value[1] = 3e-6,
            |t: &mut Tick| t.feedback.as_mut().unwrap().sample = 0,
            |t: &mut Tick| t.estimate.body_rate.0[1] = f64::INFINITY,
            |t: &mut Tick| t.estimate.attitude.0[0] = f64::NAN,
            |t: &mut Tick| t.attitude.sample = Scenario(0),
            |t: &mut Tick| t.attitude.quality = Quality::Invalid,
            |t: &mut Tick| {
                let mut rate = t.reference.rate_inertial_rad_s.vector();
                rate.0[0] *= -1.;
                t.reference.rate_inertial_rad_s = RadPerSec::new(rate);
            },
        ] {
            t = saved;
            change(&mut t);
            assert!(envelope::<Host>(&t, None).is_none());
        }
        let mut o = Orbit {
            tag: t.attitude,
            r: [6778., 0., 0.],
            v: [0., 7.6, 0.],
            a: None,
            j: None,
        };
        assert!(domain::<Host>(&o, false));
        o.v[0] = 0.18;
        assert!(!domain::<Host>(&o, false));
        o.v[0] = f64::NAN;
        assert!(!domain::<Host>(&o, false));
    }
}

#[cfg(test)]
#[test]
fn disturbed_partial_holds() {
    // Independent midpoint integration of body rate and total momentum.
    // The external torque follows the relative rate, maximizing its
    // instantaneous contribution to speed growth. No monitor suppression.
    struct Math;
    impl nav::Sqrt for Math {
        fn sqrt(x: f64) -> f64 {
            x.sqrt()
        }
    }
    let mut seed = 42u64;
    let mut draw = || {
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
        (seed >> 11) as f64 / 9007199254740992.
    };
    let j = [4., 5., 6.];
    let dt = 1. / 128.;
    // Large transverse momentum can exhaust the continuation screen before
    // ten seconds. There is no evidence to propagate in that case.
    assert!(disturbed::<Math>(1000, 40, [0.08, 0., 0.], [0., 0.00139, 0.], 37).is_none());
    for trial in 0..128 {
        let spin = 0.0011 + 0.00029 * draw();
        let alpha = if trial % 2 == 0 {
            10. * MICRO
        } else {
            -10. * MICRO
        };
        let rate = |t: f64| [0., spin + alpha * t, 0.];
        let pose = |t: f64| rotation([0., 1., 0.], t * (spin + 0.5 * alpha * t));
        let mut q = rotation([1., 0., 0.], 1000. * MICRO);
        let mut w = add(rotate(inverse(q), rate(0.)), scale([20., -15., 10.], MICRO));
        let mut h = [0.001 + 0.039 * draw(), 0., 0.01 * draw()];
        let mut bounds = None;
        for k in 0..10 {
            let t = k as f64;
            let sign = if (trial + k) % 2 == 0 { 1. } else { -1. };
            let estimate = product(q, rotation([1., 0., 0.], sign * 50. * MICRO));
            let measured = add(w, scale([1., -1., 1.], sign * 1e-7));
            let stored = add(h, scale([1., -1., 2.], sign * 1e-4));
            let inv = inverse(estimate);
            let target = rotate(inv, rate(t));
            let relative = sub(measured, target);
            let error = product(inv, pose(t));
            let gyro = cross(measured, stored);
            let transport = sub(rotate(inv, [0., alpha, 0.]), cross(measured, target));
            let command: V = core::array::from_fn(|i| {
                gyro[i] + j[i] * (transport[i] + 0.02 * error[i + 1] - 0.16 * relative[i])
            });
            let [e, speed, a] = *bounds.get_or_insert_with(|| {
                let e = upper(distance::<Math>(estimate, pose(t))).unwrap();
                let v = upper(norm::<Math>(relative)).unwrap() + 12;
                disturbed::<Math>(e, v, rotate(estimate, stored), rate(t), 37).unwrap()
            });
            let stop: [usize; 4] = core::array::from_fn(|_| (draw() * 180.) as usize);
            for n in 0..128 {
                let time = t + n as f64 * dt;
                let [x, y, z, u] = stop.map(|end| match trial % 4 {
                    0 => 0.5,
                    1 => 0.,
                    _ if n >= end => 0.,
                    _ => draw(),
                });
                let gain = [x, y, (z + u) * 0.5];
                let slope = |w: V, h: V, q: Q, time: f64| {
                    let relative = sub(w, rotate(inverse(q), rate(time)));
                    let d = scale(relative, 37e-6 / norm::<Math>(relative));
                    let dh = sub(d, cross(w, h));
                    let dw: V = core::array::from_fn(|i| (gain[i] * command[i] + dh[i]) / j[i]);
                    (dw, dh)
                };
                let turn = |v: V, s: f64| {
                    let r = norm::<Math>(v);
                    product(q, rotation(scale(v, 1. / r), r * s))
                };
                let (dw, dh) = slope(w, h, q, time);
                let mid = add(w, scale(dw, dt / 2.));
                let (dw, dh) = slope(
                    mid,
                    add(h, scale(dh, dt / 2.)),
                    turn(w, dt / 2.),
                    time + dt / 2.,
                );
                w = add(w, scale(dw, dt));
                h = add(h, scale(dh, dt));
                q = turn(mid, dt);
                let end = time + dt;
                let v = norm::<Math>(sub(rotate(q, w), rate(end))) / MICRO;
                let theta = distance::<Math>(q, pose(end)) / MICRO;
                assert!(v <= speed as f64 + a as f64 * end);
                assert!(theta <= (e + 50) as f64 + end * (speed as f64 + 0.5 * a as f64 * end));
            }
        }
    }
}
