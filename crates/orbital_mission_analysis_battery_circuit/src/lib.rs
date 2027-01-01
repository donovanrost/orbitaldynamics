//! Regulated Thevenin pack. Temperatures are K, z is fractional SOC,
//! q is effective cell capacity in coulombs. Resistances are row-major
//! by temperature then SOC. Positive cell current discharges the pack.
#[derive(Clone, Debug)]
pub struct Cell {
    /// SOC knots spanning [0, 1].
    pub z: Vec<f64>,
    /// Temperature knots in kelvin.
    pub t: Vec<f64>,
    /// Open-circuit V at reference K, by SOC.
    pub u: Vec<f64>,
    /// Open-circuit derivative in V/K by SOC.
    pub entropy: Vec<f64>,
    pub reference: f64,
    /// Polarization capacitance in F, zero disables the branch.
    pub rc: f64,
    /// Polarization resistance in ohms at each temperature, zero without RC.
    pub r1: Vec<f64>,
    /// Charge resistance in ohms, temperature-major.
    pub charge: Vec<f64>,
    /// Discharge resistance in ohms, temperature-major.
    pub discharge: Vec<f64>,
    pub q: f64,
    /// Integer cells in series.
    pub ns: f64,
    /// Integer strings in parallel.
    pub np: f64,
    pub min_v: f64,
    pub max_v: f64,
    pub charge_a: f64,
    pub discharge_a: f64,
    /// Inclusive charging window in K.
    pub cw: (f64, f64),
    /// Inclusive discharge window in K.
    pub dw: (f64, f64),
    /// Bus-to-terminal efficiency.
    pub ec: f64,
    /// Terminal-to-bus efficiency.
    pub ed: f64,
    pub reserve: f64,
}
#[derive(Debug)]
pub struct Pack(Cell);
#[derive(Default, Copy, Clone, Debug, PartialEq)]
pub struct State {
    pub soc: f64,
    pub polarization_v: f64,
    pub throughput_ah: f64,
    pub heat_j: f64,
    pub unserved_wh: f64,
    pub curtailed_wh: f64,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    InvalidCell,
    InvalidState,
    InvalidTime,
    InvalidPower,
    MissingPower,
    MissingTemperature,
    OutsideTable,
    SubstepLimit,
    /// Only returned by advance_supported, before committing a limited interval.
    Limit,
    NoProgress,
    NonFinite,
}

impl core::fmt::Display for Error {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::InvalidCell => f.write_str("invalid battery cell"),
            Self::InvalidState => f.write_str("invalid battery state"),
            Self::InvalidTime => f.write_str("invalid interval time"),
            Self::InvalidPower => f.write_str("invalid battery power"),
            Self::MissingPower => f.write_str("missing battery power"),
            Self::MissingTemperature => f.write_str("missing battery temperature"),
            Self::OutsideTable => f.write_str("outside battery table"),
            Self::SubstepLimit => f.write_str("battery substep limit reached"),
            Self::Limit => f.write_str("battery operating limit reached"),
            Self::NoProgress => f.write_str("battery integration made no progress"),
            Self::NonFinite => f.write_str("non-finite battery value"),
        }
    }
}

impl core::error::Error for Error {}

#[derive(Clone, Copy, Debug)]
pub struct Interval {
    pub start_s: f64,
    pub end_s: f64,
    pub generation_w: Option<f64>,
    pub load_w: Option<f64>,
    pub phase_w: Option<f64>,
    pub temperature_k: Option<f64>,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Step {
    pub state: State,
    pub net_w: f64,
    pub temperature_k: f64,
    pub terminal_v: f64,
    pub current_a: f64,
    pub heat_j: f64,
    pub substeps: usize,
    pub cv_substeps: usize,
    pub reserve_margin: f64,
    pub supply_margin_wh: f64,
    pub discharge_temperature_margin_k: Option<f64>,
    pub capability_margin_w: Option<f64>,
    /// Offset in seconds to the first discharge-limited piece and its reason.
    pub crossing: Option<(f64, Mode)>,
    /// Discharge constraint at the endpoint, including an event exactly at the end.
    pub endpoint_limit: Option<Mode>,
}
impl Pack {
    pub fn new(c: Cell) -> Result<Self, Error> {
        let n = c.z.len();
        let m = c.t.len();
        let axis = |x: &[f64]| (2..=128).contains(&x.len()) && x.windows(2).all(|a| a[0] < a[1]);
        let positive = |x: f64| x > 0. && x.is_finite();
        let window = |(a, b)| c.t[0] <= a && a <= b && b <= c.t[m - 1];
        if !axis(&c.z)
            || !axis(&c.t)
            || c.z[0] != 0.
            || c.z[n - 1] != 1.
            || c.t[0] < 1.
            || c.t[m - 1] > 1000.
            || !(c.t[0]..=c.t[m - 1]).contains(&c.reference)
            || !window(c.cw)
            || !window(c.dw)
            || c.u.len() != n
            || c.entropy.len() != n
            || c.r1.len() != m
            || c.charge.len() != n * m
            || c.discharge.len() != n * m
            || !c.charge.iter().chain(&c.discharge).all(|&r| positive(r))
            || !c.r1.iter().all(|&r| {
                (c.rc == 0. && r == 0.) || (positive(c.rc) && positive(r) && positive(r * c.rc))
            })
            || ![c.q, c.min_v, c.max_v, c.charge_a, c.discharge_a]
                .into_iter()
                .all(positive)
            || c.min_v >= c.max_v
            || ![c.ns, c.np]
                .into_iter()
                .all(|x| (1.0..=100000.).contains(&x) && x.fract() == 0.)
            || ![c.ec, c.ed].into_iter().all(|x| (1e-12..=1.).contains(&x))
            || !(0.0..=1.).contains(&c.reserve)
            || !c.u.iter().all(|x| (0.01..=100.).contains(x))
            || !c.entropy.iter().all(|x| (-0.1..=0.1).contains(x))
        {
            return Err(Error::InvalidCell);
        }
        for t in [c.t[0], c.t[m - 1]] {
            let mut prev = 0.;
            for (&u, &e) in c.u.iter().zip(&c.entropy) {
                let v = u + (t - c.reference) * e;
                if v <= 0. || v < prev {
                    return Err(Error::InvalidCell);
                }
                prev = v;
            }
        }
        Ok(Self(c))
    }
    pub fn cell(&self) -> &Cell {
        &self.0
    }
    fn validate(&self, s: State) -> Result<(), Error> {
        if !(0.0..=1.).contains(&s.soc)
            || !s.polarization_v.is_finite()
            || (self.0.rc == 0. && s.polarization_v != 0.)
            || !s.heat_j.is_finite()
            || ![s.throughput_ah, s.unserved_wh, s.curtailed_wh]
                .iter()
                .all(|&x| x >= 0. && x.is_finite())
        {
            return Err(Error::InvalidState);
        }
        Ok(())
    }
    pub fn operating_point(&self, temp: f64, net: f64) -> Result<OperatingPoint<'_>, Error> {
        let c = &self.0;
        if !net.is_finite() {
            return Err(Error::InvalidPower);
        }
        if !temp.is_finite() {
            return Err(Error::NonFinite);
        }
        if !(c.t[0]..=c.t[c.t.len() - 1]).contains(&temp) {
            return Err(Error::OutsideTable);
        }
        let (row, f) = bracket(&c.t, temp);
        let rp = at(&c.r1, row, f);
        let (lo, hi) = if net < 0. { c.dw } else { c.cw };
        let scale = c.ns * c.np;
        let p = if net < 0. {
            -net / c.ed / scale
        } else {
            -net * c.ec / scale
        };
        Ok(OperatingPoint {
            cell: c,
            rs: if net < 0. { &c.discharge } else { &c.charge },
            row,
            f,
            temp,
            rp,
            tau: rp * c.rc,
            p,
            margin: (temp - lo).min(hi - temp),
        })
    }
}
#[derive(Debug, PartialEq, Eq, Copy, Clone)]
pub enum Mode {
    Power,
    Current,
    Cv,
    Temperature,
    Empty,
    Ceiling,
    Peak,
    Cutoff,
}
#[derive(Debug, Copy, Clone)]
pub struct Point {
    pub i: f64,
    pub mode: Mode,
    pub r: f64,
    pub e: f64,
    pub j: usize,
    pub available: f64,
}
pub struct OperatingPoint<'a> {
    cell: &'a Cell,
    rs: &'a [f64],
    row: usize,
    f: f64,
    temp: f64,
    rp: f64,
    tau: f64,
    p: f64,
    margin: f64,
}
fn bracket(xs: &[f64], x: f64) -> (usize, f64) {
    let j = xs[1..].partition_point(|&a| a < x).min(xs.len() - 2);
    (j, (x - xs[j]) / (xs[j + 1] - xs[j]))
}
fn at(xs: &[f64], j: usize, f: f64) -> f64 {
    xs[j] + (xs[j + 1] - xs[j]) * f
}
fn decay(x: f64) -> f64 {
    if x < 1e-5 {
        x * (1. - x * (0.5 - x / 6.))
    } else {
        1. - (-x).exp()
    }
}
impl OperatingPoint<'_> {
    pub fn cell(&self) -> &Cell {
        self.cell
    }
    pub fn temperature(&self) -> f64 {
        self.temp
    }
    pub fn blocked(&self) -> bool {
        self.margin < 0.
    }
    pub fn discharge_resistance(&self, z: f64) -> f64 {
        Self {
            rs: &self.cell.discharge,
            ..*self
        }
        .properties(z)
        .1
    }
    /// Open V, series ohms, entropy V/K and lower knot index at fractional SOC.
    pub fn properties(&self, z: f64) -> (f64, f64, f64, usize) {
        let c = self.cell;
        let (j, f) = bracket(&c.z, z);
        let k = self.row * c.z.len() + j;
        let a = at(self.rs, k, f);
        let r = a + (at(self.rs, k + c.z.len(), f) - a) * self.f;
        let e = at(&c.entropy, j, f);
        (at(&c.u, j, f) + (self.temp - c.reference) * e, r, e, j)
    }
    /// Constant-power operating point at fractional SOC and polarization V.
    pub fn current(&self, z: f64, v: f64) -> Option<Point> {
        let c = self.cell;
        let (u, r, e, j) = self.properties(z);
        let x = u - v;
        let p = self.p;
        let (magnitude, kind) = if self.margin < 0. {
            (0., Mode::Temperature)
        } else if p > 0. && z <= 0. {
            (0., Mode::Empty)
        } else if p < 0. && (x >= c.max_v || z >= 1.) {
            (0., Mode::Ceiling)
        } else if p > 0. {
            let peak = (x / (2. * r)).max(0.);
            let cutoff = ((x - c.min_v) / r).max(0.);
            if c.discharge_a <= peak.min(cutoff) {
                (c.discharge_a, Mode::Current)
            } else if peak <= cutoff {
                (peak, Mode::Peak)
            } else {
                (cutoff, Mode::Cutoff)
            }
        } else {
            let cv = ((c.max_v - x) / r).max(0.);
            if c.charge_a <= cv {
                (c.charge_a, Mode::Current)
            } else {
                (cv, Mode::Cv)
            }
        };
        // Applying the sign after inhibition preserves negative zero on charge.
        let limit = if p > 0. { magnitude } else { -magnitude };
        let available = limit * (x - limit * r);

        let (i, mode) = if p == 0. {
            (0., Mode::Power)
        } else if (p < 0. && available > p) || (p > 0. && available < p) {
            (limit, kind)
        } else {
            (
                2. * p / (x + (x * x - 4. * r * p).max(0.).sqrt()),
                Mode::Power,
            )
        };
        [i, r, e, available, u]
            .iter()
            .all(|v| v.is_finite())
            .then_some(Point {
                i,
                mode,
                r,
                e,
                j,
                available,
            })
    }
    // Solve the homogeneous CV system in (current, polarization).
    // The slow root follows from the determinant to avoid cancellation.
    /// Mean cell A, end polarization V and irreversible J during voltage taper.
    pub fn taper(&self, v: f64, a: &Point, r: f64, h: f64) -> (f64, f64, f64) {
        let c = self.cell;
        let Some(&[za, zb]) = c.z.get(a.j..).and_then(|s| s.get(..2)) else {
            return (f64::NAN, f64::NAN, f64::NAN);
        };

        let k = (self.properties(zb).0 - self.properties(za).0) / (zb - za) / c.q;
        let i = if r == a.r { a.i } else { a.i * a.r / r };
        let mean = |x: f64| if x == 0. { 1. } else { decay(x) / x };
        let (avg, w) = if self.rp == 0. {
            (i * mean(k * h / r), 0.)
        } else {
            let a = (k + self.rp / self.tau) / r;
            let b = 1. / self.tau;
            let gap = ((a - b) * (a - b) + 4. * self.rp * b * b / r).sqrt();
            let fast = (a + b + gap) / 2.;
            let slow = k * b / (r * fast);
            let di = -a * i + b * v / r;
            let dv = (self.rp * i - v) * b;
            let fi = -(di + slow * i) / gap;
            let fv = -(dv + slow * v) / gap;
            let x = slow * h;
            let y = fast * h;
            (
                (i - fi) * mean(x) + fi * mean(y),
                v - (v - fv) * decay(x) - fv * decay(y),
            )
        };
        let work = avg * h * (r * i + v - k * avg * h / 2.);
        (avg, w, (work - c.rc * (w - v) * (w + v) / 2.).max(0.))
    }
    /// End V, mean V and resistor J under constant cell A for h positive seconds.
    pub fn relax(&self, v: f64, i: f64, h: f64) -> (f64, f64, f64) {
        if self.rp == 0. {
            return (0., 0., 0.);
        }
        let a = i * self.rp;
        let b = v - a;
        let d = decay(h / self.tau);
        let mean = a + b * d * self.tau / h;
        let heat = (a * a * h + 2. * a * b * self.tau * d + b * b * self.tau * d * (2. - d) / 2.)
            / self.rp;
        (v + (a - v) * d, mean, heat.max(0.))
    }
}
impl Pack {
    /// Resolve one half-open interval. An instantaneous check needs only temperature.
    pub fn step(&self, state: State, i: Interval) -> Result<Step, Error> {
        let dt = i.end_s - i.start_s;
        if dt < 0. || !dt.is_finite() {
            return Err(Error::InvalidTime);
        }
        let net = if dt == 0. {
            0.
        } else {
            let [Some(g), Some(l), Some(p)] = [i.generation_w, i.load_w, i.phase_w] else {
                return Err(Error::MissingPower);
            };
            if ![g, l, p].into_iter().all(|x| (0.0..=1e12).contains(&x)) {
                return Err(Error::InvalidPower);
            }
            g - l - p
        };
        self.advance(
            state,
            i.temperature_k.ok_or(Error::MissingTemperature)?,
            net,
            dt,
        )
    }
    /// Integrate signed bus watts at fixed K for dt seconds. The input is never mutated.
    pub fn advance(&self, state: State, temp: f64, net: f64, dt: f64) -> Result<Step, Error> {
        self.integrate::<false>(state, temp, net, dt)
    }

    /// Stop immediately on a below-reserve endpoint or an infeasible discharge
    /// prediction, even if bisection would subsequently reject that trial.
    pub fn advance_supported(
        &self,
        state: State,
        temp: f64,
        net: f64,
        dt: f64,
    ) -> Result<Step, Error> {
        self.integrate::<true>(state, temp, net, dt)
    }

    fn integrate<const SUPPORTED: bool>(
        &self,
        state: State,
        temp: f64,
        net: f64,
        dt: f64,
    ) -> Result<Step, Error> {
        self.validate(state)?;
        if dt < 0. || !dt.is_finite() {
            return Err(Error::InvalidTime);
        }
        let c = &self.0;
        let m = self.operating_point(temp, net)?;
        let scale = c.ns * c.np;
        let p = m.p;
        let (mut z, mut v) = (state.soc, state.polarization_v);
        let (mut miss, mut terminal_v, mut current_a, mut crossing) = (0., 0., 0., None);
        let (mut time, mut ah, mut heat, mut spill, mut steps, mut cv) = (0., 0., 0., 0., 0, 0);
        let mut capability = f64::INFINITY;
        let mut endpoint_limit = None;

        if SUPPORTED && z < c.reserve {
            return Err(Error::Limit);
        }
        let current = |z, v| {
            let point = m.current(z, v).ok_or(Error::NonFinite)?;
            if SUPPORTED && p > 0. && point.mode != Mode::Power {
                return Err(Error::Limit);
            }
            Ok(point)
        };
        while time < dt {
            if steps >= 4096 {
                return Err(Error::SubstepLimit);
            }
            let a = current(z, v)?;
            let mut h = dt - time;
            // At discharge cutoff the voltage constraint feeds polarization
            // back into current. Resolve its shorter effective time constant.
            if a.mode == Mode::Cutoff {
                h = h.min(if m.rp > 0. {
                    0.1 * m.tau * a.r / (a.r + m.rp)
                } else {
                    1.
                });
            }
            let tol = (h * 1e-9).clamp(1e-10, 1e-5);
            let mut left = 0.;
            let mut right = None;
            loop {
                if time + h <= time {
                    return Err(Error::NoProgress);
                }
                let (_, mean, _) = m.relax(v, a.i, h);
                let mid = (z - a.i * h / (2. * c.q)).clamp(0., 1.);
                let b = current(mid, mean)?;
                let (i, w, avg, irreversible) = if a.mode == Mode::Cv {
                    let (predicted, _, _) = m.taper(v, &a, a.r, h);
                    let r = m
                        .properties((z - predicted * h / (2. * c.q)).clamp(0., 1.))
                        .1;
                    let (amps, w, joules) = m.taper(v, &a, r, h);
                    (amps, w, 0., joules)
                } else {
                    let (w, avg, loss) = m.relax(v, b.i, h);
                    (b.i, w, avg, b.i * b.i * b.r * h + loss)
                };
                if ![i, w, avg, irreversible].iter().all(|x| x.is_finite()) {
                    return Err(Error::NonFinite);
                }
                let raw = z - i * h / c.q;
                let next = raw.clamp(0., 1.);
                let last = current(next, w)?;
                let event = a.mode != b.mode || a.mode != last.mode || a.j != last.j || raw != next;
                if event && h - left > tol {
                    let knot = c.z[if i > 0. { a.j } else { a.j + 1 }];
                    let estimate = if right.is_none() && i != 0. && (a.j != last.j || raw != next) {
                        (z - knot) * c.q / i
                    } else {
                        0.
                    };
                    right = Some(h);
                    h = if estimate > left && estimate < h {
                        estimate
                    } else {
                        (left + h) / 2.
                    };
                    if h <= left || Some(h) == right {
                        return Err(Error::NoProgress);
                    }
                    continue;
                }
                if !event && let Some(hi) = right {
                    left = h;
                    h = if hi - h <= tol { hi } else { (h + hi) / 2. };
                    if h <= left {
                        return Err(Error::NoProgress);
                    }
                    continue;
                }

                if SUPPORTED && next < c.reserve {
                    return Err(Error::Limit);
                }
                let delivered = if a.mode == Mode::Power {
                    p
                } else if a.mode == Mode::Cv {
                    i * c.max_v
                } else {
                    i * (m.properties((z + next) / 2.).0 - avg) - i * i * b.r
                };
                let gap = (p - delivered) * scale * h / 3600.;
                if p > 0. {
                    miss += (gap * c.ed).max(0.);
                    if a.mode != Mode::Power {
                        crossing.get_or_insert((time, a.mode));
                    }
                }
                endpoint_limit = (p > 0. && last.mode != Mode::Power).then_some(last.mode);
                current_a = last.i * c.np;
                terminal_v = (m.properties(next).0 - w - last.i * last.r) * c.ns;
                if p < 0. {
                    spill += (-gap / c.ec).max(0.)
                }
                capability = capability.min((a.available.min(last.available) - p) * scale * c.ed);
                let entropy = if a.mode == Mode::Cv {
                    m.properties((z + next) / 2.).2
                } else {
                    b.e
                };
                heat += (irreversible - i * temp * entropy * h) * scale;
                ah += i.abs() * c.np * h / 3600.;
                z = next;
                v = w;
                time += h;
                steps += 1;
                cv += usize::from(a.mode == Mode::Cv);
                break;
            }
        }
        let next = State {
            soc: z,
            polarization_v: v,
            throughput_ah: state.throughput_ah + ah,
            heat_j: state.heat_j + heat,
            unserved_wh: state.unserved_wh + miss,
            curtailed_wh: state.curtailed_wh + spill,
        };
        self.validate(next).map_err(|_| Error::NonFinite)?;
        if !terminal_v.is_finite() || !current_a.is_finite() || (dt > 0. && !capability.is_finite())
        {
            return Err(Error::NonFinite);
        }
        let discharge = net < 0. && dt > 0.;
        Ok(Step {
            state: next,
            net_w: net,
            temperature_k: temp,
            terminal_v,
            current_a,
            heat_j: heat,
            substeps: steps,
            cv_substeps: cv,
            reserve_margin: state.soc.min(z) - c.reserve,
            supply_margin_wh: -miss,
            discharge_temperature_margin_k: discharge.then_some(m.margin),
            capability_margin_w: discharge.then_some(capability),
            crossing,
            endpoint_limit,
        })
    }
}
/// First violation of each constraint across committed intervals.
#[derive(Default, Debug, PartialEq, Clone, Copy)]
pub struct Violations {
    /// First violations as (interval index, seconds from interval start).
    /// Reserve is sampled at endpoints, never interpolated.
    pub reserve: Option<(usize, f64)>,
    pub supply: Option<(usize, f64)>,
    pub capability: Option<(usize, f64, Mode)>,
    pub temperature: Option<(usize, f64)>,
}
impl Violations {
    /// Record an accepted step at global index `k` using its starting state.
    pub fn record(&mut self, pack: &Pack, k: usize, previous: State, x: &Step, dt: f64) {
        if x.reserve_margin < 0. {
            self.reserve.get_or_insert((
                k,
                if previous.soc < pack.cell().reserve {
                    0.
                } else {
                    dt
                },
            ));
        }
        if x.supply_margin_wh < 0. {
            self.supply
                .get_or_insert((k, x.crossing.map_or(dt, |c| c.0)));
        }
        if x.capability_margin_w.is_some_and(|m| m < 0.) {
            // A predictor may land at the limit on the final sample, before
            // a limited piece starts. Preserve the scalar crossing in Step.
            if let Some((offset, mode)) = x.crossing.or_else(|| x.endpoint_limit.map(|m| (dt, m))) {
                self.capability.get_or_insert((k, offset, mode));
            }
        }
        if x.discharge_temperature_margin_k.is_some_and(|m| m < 0.) {
            self.temperature.get_or_insert((k, 0.));
        }
    }
}

#[derive(Debug)]
pub struct History {
    pub steps: Vec<Step>,
    pub state: State,
    pub violations: Violations,
}

#[derive(Debug)]
pub struct Failure {
    pub error: Error,
    /// The rejected interval is at progress.steps.len().
    pub progress: Box<History>,
}

impl core::fmt::Display for Failure {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        write!(f, "battery interval {} failed", self.progress.steps.len())
    }
}

impl core::error::Error for Failure {
    fn source(&self) -> Option<&(dyn core::error::Error + 'static)> {
        Some(&self.error)
    }
}

/// Replay contiguous intervals in caller seconds. Physical violations advance
/// the state. Errors carry only the prefix of successfully integrated rows.
pub fn replay(pack: &Pack, initial: State, rows: &[Interval]) -> Result<History, Failure> {
    let mut h = History {
        steps: Vec::with_capacity(rows.len()),
        state: initial,
        violations: Violations::default(),
    };
    if let Err(error) = pack.validate(initial) {
        return Err(Failure {
            error,
            progress: Box::new(h),
        });
    }
    for (k, &row) in rows.iter().enumerate() {
        let step = if k > 0 && rows[k - 1].end_s != row.start_s {
            Err(Error::InvalidTime)
        } else {
            pack.step(h.state, row)
        };
        let x = match step {
            Ok(x) => x,
            Err(error) => {
                return Err(Failure {
                    error,
                    progress: Box::new(h),
                });
            }
        };
        let dt = row.end_s - row.start_s;
        h.violations.record(pack, k, h.state, &x, dt);
        h.state = x.state;
        h.steps.push(x);
    }
    Ok(h)
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
    check::<Failure>();
};
