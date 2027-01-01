//! Fixed-clock potential service for one declared downlink. Times are seconds
//! from one origin. Sample both endpoints, report half-open usable intervals.
//! Same-sign excursions between grid points can be missed regardless of tolerance.
#![forbid(unsafe_code)]

mod radio;
mod transmission;
pub use radio::*;
use std::collections::HashMap;
pub use transmission::*;

#[derive(Debug, Clone, Copy)]
/// Finite nonnegative start and strictly later end on a common seconds axis.
pub struct Contact {
    pub starts_at_s: f64,
    pub ends_at_s: f64,
}
#[derive(Debug, Clone, Copy)]
/// Both values positive, tolerance no larger than the step. Choose a step
/// that resolves the shortest excursion relevant to this calculation.
pub struct Controls {
    pub max_step_s: f64,
    pub time_tolerance_s: f64,
}
#[derive(Debug, Clone, Copy)]
/// Inclusive mask in [0, 90] degrees and nonnegative lock time per closure.
pub struct Policy {
    pub minimum_elevation_deg: f64,
    pub acquisition_s: f64,
}
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Observation {
    pub time_s: f64,
    pub elevation_deg: f64,
    /// None when masked or at a polarization null.
    pub cn0_db_hz: Option<f64>,
}
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Segment {
    pub closure_start_s: f64,
    pub starts_at_s: f64,
    pub ends_at_s: f64,
}
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Extrema {
    pub minimum_db: f64,
    pub minimum_at_s: f64,
    pub maximum_db: f64,
    pub maximum_at_s: f64,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Status {
    Supported,
    NoUsableInterval,
}
#[derive(Debug, Clone, PartialEq)]
/// Potential service, before allocation or inventory limits. Clock index is
/// zero-based in the ascending eligible frontier. Equal volumes favor the first.
pub struct PassService {
    pub clock_index: usize,
    pub symbol_rate_sps: f64,
    pub information_rate_bps: f64,
    pub segments: Vec<Segment>,
    pub supported_bits: f64,
    pub status: Status,
    /// Number of distinct sampled epochs, including losing clock probes.
    pub evaluation_count: usize,
    pub margin: Option<Extrema>,
    /// Visible seconds in successive 5° bins, zenith in the last bin.
    pub elevation_dwell_s: [f64; 18],
}
impl PassService {
    /// After allocation, offer each (start s, end s, net bit/s) to the recorder.
    pub fn intervals(&self) -> impl Iterator<Item = (f64, f64, f64)> + '_ {
        self.segments
            .iter()
            .map(|s| (s.starts_at_s, s.ends_at_s, self.information_rate_bps))
    }
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    Contact,
    Controls,
    GridSize,
    Policy,
    Clocks,
    Observation,
    ProbeSequence,
    Arithmetic,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Contact => f.write_str("invalid contact"),
            Self::Controls => f.write_str("invalid search controls"),
            Self::GridSize => f.write_str("invalid contact grid size"),
            Self::Policy => f.write_str("invalid link policy"),
            Self::Clocks => f.write_str("invalid symbol rate clocks"),
            Self::Observation => f.write_str("invalid link observation"),
            Self::ProbeSequence => f.write_str("unexpected probe sequence"),
            Self::Arithmetic => f.write_str("link arithmetic failed"),
        }
    }
}

impl core::error::Error for Error {}

#[derive(Debug, PartialEq)]
pub enum SolveError<E> {
    Invalid(Error),
    Provider(E),
    Radio(RadioError),
}

impl<E: core::fmt::Display> core::fmt::Display for SolveError<E> {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Invalid(_) => f.write_str("invalid pass search"),
            Self::Provider(_) => f.write_str("link observation provider failed"),
            Self::Radio(_) => f.write_str("radio evaluation failed"),
        }
    }
}

impl<E: core::error::Error + 'static> core::error::Error for SolveError<E> {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        match self {
            Self::Invalid(cause) => Some(cause),
            Self::Provider(cause) => Some(cause),
            Self::Radio(cause) => Some(cause),
        }
    }
}

impl Contact {
    /// Preserve the original grid arithmetic, including repeated rounded epochs.
    pub fn grid(self, c: Controls) -> Result<impl Iterator<Item = f64>, Error> {
        let (a, b) = (self.starts_at_s, self.ends_at_s);
        if !a.is_finite() || a < 0. || !b.is_finite() || b <= a {
            return Err(Error::Contact);
        }
        if !positive(c.max_step_s)
            || !positive(c.time_tolerance_s)
            || c.time_tolerance_s > c.max_step_s
            || a + c.max_step_s <= a
        {
            return Err(Error::Controls);
        }
        let n = ((b - a) / c.max_step_s).ceil();
        if n < 1. || n >= usize::MAX as f64 {
            return Err(Error::GridSize);
        }
        Ok((0..n as usize)
            .map(move |i| a + i as f64 * c.max_step_s)
            .take_while(move |&t| t < b)
            .chain([b]))
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Visibility,
    Closure,
}
#[derive(Clone, Copy, Debug)]
pub struct Bracket {
    pub start_s: f64,
    pub stop_s: f64,
    pub left: bool,
    /// Degrees for visibility, dB-Hz for closure.
    pub threshold: f64,
}
impl Phase {
    fn accepts(self, s: Observation, threshold: f64) -> bool {
        match self {
            Self::Visibility => s.elevation_deg >= threshold,
            Self::Closure => s.cn0_db_hz.is_some_and(|v| v >= threshold),
        }
    }
}
fn check(s: Observation, t: f64, mask: f64) -> Result<(), Error> {
    if s.time_s.to_bits() != t.to_bits() {
        return Err(Error::ProbeSequence);
    }
    if !(-90. ..=90.).contains(&s.elevation_deg)
        || s.cn0_db_hz
            .is_some_and(|v| !v.is_finite() || s.elevation_deg < mask)
    {
        return Err(Error::Observation);
    }
    Ok(())
}

/// Immutable batch of requests. Evaluate brackets in order, depth first,
/// sharing midpoint observations across clocks. No callback crosses an FFI.
#[derive(Debug)]
pub struct Search {
    samples: Vec<Observation>,
    clocks: Vec<Clock>,
    policy: Policy,
    tolerance: f64,
    phase: Phase,
    brackets: Vec<Bracket>,
}
#[derive(Debug)]
pub enum Step {
    Probe(Search),
    Done(PassService),
}

fn validate(policy: Policy, clocks: &[Clock]) -> Result<(), Error> {
    if !(0. ..=90.).contains(&policy.minimum_elevation_deg)
        || !policy.acquisition_s.is_finite()
        || policy.acquisition_s < 0.
    {
        return Err(Error::Policy);
    }
    if clocks.is_empty()
        || clocks
            .windows(2)
            .any(|w| w[0].symbol_rate_sps >= w[1].symbol_rate_sps)
        || clocks.iter().any(|c| {
            !positive(c.symbol_rate_sps)
                || !positive(c.information_rate_bps)
                || !positive(c.occupied_bandwidth_hz)
                || !c.closure_c_n0_db_hz.is_finite()
        })
    {
        return Err(Error::Clocks);
    }
    Ok(())
}

impl Search {
    /// Validate caller-supplied grid epochs, then request only changing brackets.
    pub fn start(
        contact: Contact,
        controls: Controls,
        policy: Policy,
        clocks: &[Clock],
        mut samples: Vec<Observation>,
    ) -> Result<Step, Error> {
        validate(policy, clocks)?;
        let mut times = contact.grid(controls)?;
        for &s in &samples {
            check(
                s,
                times.next().ok_or(Error::ProbeSequence)?,
                policy.minimum_elevation_deg,
            )?
        }
        if times.next().is_some() {
            return Err(Error::ProbeSequence);
        }
        // Map.new keeps the last observation when grid epochs round together.
        samples.dedup_by(|later, earlier| {
            if later.time_s == earlier.time_s {
                *earlier = *later;
                true
            } else {
                false
            }
        });
        let mut search = Self {
            samples,
            policy,
            clocks: clocks.to_vec(),
            tolerance: controls.time_tolerance_s,
            phase: Phase::Visibility,
            brackets: Vec::new(),
        };
        search.find(policy.minimum_elevation_deg);
        if search.brackets.is_empty() {
            search.closure()
        } else {
            Ok(Step::Probe(search))
        }
    }
    pub fn phase(&self) -> Phase {
        self.phase
    }
    pub fn brackets(&self) -> &[Bracket] {
        &self.brackets
    }
    fn find(&mut self, threshold: f64) {
        for pair in self.samples.windows(2) {
            let left = self.phase.accepts(pair[0], threshold);
            if left != self.phase.accepts(pair[1], threshold) {
                self.brackets.push(Bracket {
                    start_s: pair[0].time_s,
                    stop_s: pair[1].time_s,
                    left,
                    threshold,
                });
            }
        }
    }
    fn closure(mut self) -> Result<Step, Error> {
        self.phase = Phase::Closure;
        self.brackets.clear();
        for i in 0..self.clocks.len() {
            self.find(self.clocks[i].closure_c_n0_db_hz)
        }
        if self.brackets.is_empty() {
            self.finish(&[], &[]).map(Step::Done)
        } else {
            Ok(Step::Probe(self))
        }
    }

    /// Only new observations in first-request order. Reject missing, extra,
    /// repeated or misplaced epochs. Always select the last known closing side.
    pub fn supply(&self, probes: &[Observation]) -> Result<Step, Error> {
        let mut iter = probes.iter();
        let result = self.refine(|_| iter.next().copied().ok_or(Error::ProbeSequence), |e| e)?;
        if iter.next().is_some() {
            return Err(Error::ProbeSequence);
        }
        Ok(result)
    }
    fn refine<E>(
        &self,
        mut sample: impl FnMut(f64) -> Result<Observation, E>,
        invalid: impl Fn(Error) -> E,
    ) -> Result<Step, E> {
        let mut cache = HashMap::new();
        let mut probes = Vec::new();
        let mut edges = Vec::with_capacity(self.brackets.len());
        for br in &self.brackets {
            let (mut a, mut b) = (br.start_s, br.stop_s);
            loop {
                let mid = a + (b - a) / 2.;
                if b - a <= self.tolerance || mid == a || mid == b {
                    break;
                }
                let s = if let Some(&s) = cache.get(&mid.to_bits()) {
                    s
                } else {
                    let s = sample(mid)?;
                    check(s, mid, self.policy.minimum_elevation_deg).map_err(&invalid)?;
                    cache.insert(mid.to_bits(), s);
                    probes.push(s);
                    s
                };
                if self.phase.accepts(s, br.threshold) == br.left {
                    a = mid
                } else {
                    b = mid
                }
            }
            edges.push(if br.left { a } else { b });
        }
        match self.phase {
            Phase::Visibility => {
                let mut samples = self.samples.clone();
                samples.extend(probes);
                samples.sort_unstable_by(|a, b| a.time_s.total_cmp(&b.time_s));
                Self {
                    samples,
                    clocks: self.clocks.clone(),
                    policy: self.policy,
                    tolerance: self.tolerance,
                    phase: Phase::Closure,
                    brackets: Vec::new(),
                }
                .closure()
                .map_err(invalid)
            }
            Phase::Closure => self
                .finish(&edges, &probes)
                .map(Step::Done)
                .map_err(invalid),
        }
    }
    fn finish(&self, edges: &[f64], probes: &[Observation]) -> Result<PassService, Error> {
        let mut edges = edges.iter();
        let mut winner = (0, 0., Vec::new());
        for (index, row) in self.clocks.iter().enumerate() {
            let closes = |s| Phase::Closure.accepts(s, row.closure_c_n0_db_hz);
            let mut start = closes(self.samples[0]).then_some(self.samples[0].time_s);
            let mut segments = Vec::new();
            let mut bits = 0.;
            let mut close = |a: f64, b: f64| -> Result<(), Error> {
                let usable = a + self.policy.acquisition_s;
                if !usable.is_finite() {
                    return Err(Error::Arithmetic);
                }
                if usable < b {
                    bits += (b - usable) * row.information_rate_bps;
                    segments.push(Segment {
                        closure_start_s: a,
                        starts_at_s: usable,
                        ends_at_s: b,
                    });
                }
                Ok(())
            };
            for &s in self.samples.iter().skip(1) {
                if closes(s) != start.is_some() {
                    let edge = *edges.next().ok_or(Error::ProbeSequence)?;
                    if let Some(a) = start.take() {
                        close(a, edge)?
                    } else {
                        start = Some(edge)
                    }
                }
            }
            if let Some(a) = start {
                close(a, self.samples[self.samples.len() - 1].time_s)?
            }
            if !bits.is_finite() {
                return Err(Error::Arithmetic);
            }
            if index == 0 || bits > winner.1 {
                winner = (index, bits, segments)
            }
        }
        let (clock_index, supported_bits, segments) = winner;
        let clock = self.clocks[clock_index];
        let mut margin = None;
        for s in self.samples.iter().chain(probes) {
            if let Some(cn0) = s.cn0_db_hz {
                let m = cn0 - clock.closure_c_n0_db_hz;
                if !m.is_finite() {
                    return Err(Error::Arithmetic);
                }
                let t = s.time_s;
                let e = margin.get_or_insert(Extrema {
                    minimum_db: m,
                    maximum_db: m,
                    minimum_at_s: t,
                    maximum_at_s: t,
                });
                if (m, t) < (e.minimum_db, e.minimum_at_s) {
                    e.minimum_db = m;
                    e.minimum_at_s = t
                }
                if (m, t) > (e.maximum_db, e.maximum_at_s) {
                    e.maximum_db = m;
                    e.maximum_at_s = t
                }
            }
        }
        Ok(PassService {
            clock_index,
            symbol_rate_sps: clock.symbol_rate_sps,
            information_rate_bps: clock.information_rate_bps,
            segments,
            supported_bits,
            status: if supported_bits > 0. {
                Status::Supported
            } else {
                Status::NoUsableInterval
            },
            evaluation_count: self.samples.len() + probes.len(),
            margin,
            elevation_dwell_s: dwell(&self.samples, self.policy.minimum_elevation_deg)?,
        })
    }
}

// Closure probes affect extrema, never the piecewise-linear elevation trace.
fn dwell(samples: &[Observation], mask: f64) -> Result<[f64; 18], Error> {
    let mut bins = [0.; 18];
    let bin = |x: f64| ((x / 5.).floor() as usize).min(17);
    for p in samples.windows(2) {
        let dt = p[1].time_s - p[0].time_s;
        let (a, b) = (p[0].elevation_deg, p[1].elevation_deg);
        let (lo, hi) = (a.min(b), a.max(b));
        if hi < mask {
            continue;
        }
        if hi == lo {
            bins[bin(hi)] += dt;
            continue;
        }
        let floor = lo.max(mask);
        for (i, total) in bins
            .iter_mut()
            .enumerate()
            .take(bin(hi) + 1)
            .skip(bin(floor))
        {
            let base = (5 * i) as f64;
            let span = hi.min(base + 5.) - floor.max(base);
            *total += dt * span.max(0.) / (hi - lo);
        }
    }
    if bins.iter().all(|v| v.is_finite()) {
        Ok(bins)
    } else {
        Err(Error::Arithmetic)
    }
}

/// Solver for an external RF provider. The callback supplies elevation and
/// optional C/N0, with masking already applied. Stops at the first failure.
pub fn solve_sampled<E>(
    contact: Contact,
    controls: Controls,
    policy: Policy,
    clocks: &[Clock],
    mut provider: impl FnMut(f64) -> Result<(f64, Option<f64>), E>,
) -> Result<PassService, SolveError<E>> {
    drive(contact, controls, policy, clocks, |t| {
        provider(t).map_err(SolveError::Provider)
    })
}

fn drive<E>(
    contact: Contact,
    controls: Controls,
    policy: Policy,
    clocks: &[Clock],
    mut provider: impl FnMut(f64) -> Result<(f64, Option<f64>), SolveError<E>>,
) -> Result<PassService, SolveError<E>> {
    validate(policy, clocks).map_err(SolveError::Invalid)?;
    let mut sample = |t| {
        let (elevation_deg, cn0_db_hz) = provider(t)?;
        let s = Observation {
            time_s: t,
            elevation_deg,
            cn0_db_hz,
        };
        check(s, t, policy.minimum_elevation_deg).map_err(SolveError::Invalid)?;
        Ok(s)
    };
    let grid = contact
        .grid(controls)
        .map_err(SolveError::Invalid)?
        .map(&mut sample)
        .collect::<Result<Vec<_>, _>>()?;
    let mut step =
        Search::start(contact, controls, policy, clocks, grid).map_err(SolveError::Invalid)?;
    loop {
        match step {
            Step::Probe(search) => step = search.refine(&mut sample, SolveError::Invalid)?,
            Step::Done(pass) => return Ok(pass),
        }
    }
}

/// Solve a potential downlink from caller geometry and analytic terminals.
/// Use [Transmission::prepare] for the clock slice. The callback receives
/// seconds in grid order, then depth-first probes for visibility and each
/// eligible clock. Bounds on work and memory depend on resolution, number
/// of clocks and number of detected crossings. The caller budgets all three.
pub fn solve<E>(
    radio: &Radio,
    contact: Contact,
    controls: Controls,
    policy: Policy,
    clocks: &[Clock],
    mut geometry: impl FnMut(f64) -> Result<Geometry, E>,
) -> Result<PassService, SolveError<E>> {
    drive(contact, controls, policy, clocks, |t| {
        let g = geometry(t).map_err(SolveError::Provider)?;
        let outcome = radio
            .sample(g, policy.minimum_elevation_deg)
            .map_err(SolveError::Radio)?;
        Ok((
            g.elevation_deg,
            match outcome {
                Reception::Cn0DbHz(v) => Some(v),
                _ => None,
            },
        ))
    })
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
    check::<SolveError<core::convert::Infallible>>();
    check::<RadioError>();
    check::<TransmissionError>();
};
