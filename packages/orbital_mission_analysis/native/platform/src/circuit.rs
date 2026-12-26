//! Supported circuit steps only. A limit violation returns the untouched
//! prefix so the scalar callback can record the crossing and evidence.
use super::Stop;

#[derive(rustler::NifMap)]
pub(super) struct Cell {
    z: Vec<f64>,
    t: Vec<f64>,
    u: Vec<f64>,
    entropy: Vec<f64>,
    reference: f64,
    rc: f64,
    r1: Vec<f64>,
    charge: Vec<f64>,
    discharge: Vec<f64>,
    q: f64,
    ns: f64,
    np: f64,
    min_v: f64,
    max_v: f64,
    charge_a: f64,
    discharge_a: f64,
    cw: (f64, f64),
    dw: (f64, f64),
    ec: f64,
    ed: f64,
    reserve: f64,
    temperature: Option<f64>,
}

pub(super) type State = (f64, f64, f64, f64, f64);
#[derive(rustler::NifMap, Clone, Copy)]
pub(super) struct Batch {
    state: State,
    low: State,
    high: State,
    capability: Option<f64>,
    temperature_margin: Option<f64>,
    pub count: usize,
    pub last: f64,
    pub stop: Option<Stop>,
    pieces: (usize, usize, usize, usize),
    histogram: (usize, usize, usize, usize, usize),
}

#[derive(PartialEq, Copy, Clone)]
enum Mode {
    Power,
    Current,
    Cv,
    Blocked,
}
struct Point {
    i: f64,
    mode: Mode,
    r: f64,
    e: f64,
    j: usize,
    available: f64,
}
struct Interval<'a> {
    cell: &'a Cell,
    rs: &'a [f64],
    row: usize,
    f: f64,
    temp: f64,
    rp: f64,
    tau: f64,
    p: f64,
    blocked: bool,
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
impl Interval<'_> {
    fn properties(&self, z: f64) -> (f64, f64, f64, usize) {
        let c = self.cell;
        let (j, f) = bracket(&c.z, z);
        let k = self.row * c.z.len() + j;
        let a = at(self.rs, k, f);
        let r = a + (at(self.rs, k + c.z.len(), f) - a) * self.f;
        let e = at(&c.entropy, j, f);
        (at(&c.u, j, f) + (self.temp - c.reference) * e, r, e, j)
    }
    fn current(&self, z: f64, v: f64) -> Option<Point> {
        let c = self.cell;
        let (u, r, e, j) = self.properties(z);
        let x = u - v;
        let p = self.p;
        let (limit, kind) = if self.blocked
            || (p < 0. && x >= c.max_v)
            || (p < 0. && z >= 1.)
            || (p > 0. && z <= 0.)
        {
            (0., Mode::Blocked)
        } else if p > 0. {
            (
                c.discharge_a
                    .min((x / (2. * r)).max(0.))
                    .min(((x - c.min_v) / r).max(0.)),
                Mode::Current,
            )
        } else {
            let cv = ((c.max_v - x) / r).max(0.);
            if c.charge_a <= cv {
                (-c.charge_a, Mode::Current)
            } else {
                (-cv, Mode::Cv)
            }
        };
        let available = limit * (x - limit * r);
        if p > 0. && available < p {
            return None;
        }
        let (i, mode) = if p == 0. {
            (0., Mode::Power)
        } else if p < 0. && available > p {
            (limit, kind)
        } else {
            (
                2. * p / (x + (x * x - 4. * r * p).max(0.).sqrt()),
                Mode::Power,
            )
        };
        Some(Point {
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
    fn taper(&self, v: f64, a: &Point, r: f64, h: f64) -> (f64, f64, f64) {
        let c = self.cell;
        let za = c.z[a.j];
        let zb = c.z[a.j + 1];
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
    fn relax(&self, v: f64, i: f64, h: f64) -> (f64, f64, f64) {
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
impl Batch {
    pub fn new(state: State, last: f64) -> Self {
        Self {
            state,
            low: state,
            high: state,
            capability: None,
            temperature_margin: None,
            count: 0,
            last,
            stop: None,
            pieces: (0, 0, 0, 0),
            histogram: (0, 0, 0, 0, 0),
        }
    }
    fn commit(&mut self, next: State, end: f64) {
        self.state = next;
        self.low.0 = self.low.0.min(next.0);
        self.high.0 = self.high.0.max(next.0);
        self.low.1 = self.low.1.min(next.1);
        self.high.1 = self.high.1.max(next.1);
        self.high.2 = next.2;
        self.low.3 = self.low.3.min(next.3);
        self.high.3 = self.high.3.max(next.3);
        self.high.4 = next.4;
        self.count += 1;
        self.last = end;
    }
    pub fn advance(&mut self, c: &Cell, net: f64, end: f64, node: Option<f64>) -> Option<f64> {
        let temp = node.or(c.temperature)?;
        let n = c.z.len();
        let m = c.t.len();
        if !(2..=128).contains(&n)
            || !(2..=128).contains(&m)
            || c.r1.len() != m
            || c.u.len() != n
            || c.entropy.len() != n
            || c.charge.len() != n * m
            || c.discharge.len() != n * m
            || temp < c.t[0]
            || temp > c.t[m - 1]
        {
            return None;
        }
        let (row, f) = bracket(&c.t, temp);
        let rp = at(&c.r1, row, f);
        let (lo, hi) = if net < 0. { c.dw } else { c.cw };
        let margin = (temp - lo).min(hi - temp);
        let scale = c.ns * c.np;
        let p = if net < 0. {
            -net / c.ed / scale
        } else {
            -net * c.ec / scale
        };
        let m = Interval {
            cell: c,
            rs: if net < 0. { &c.discharge } else { &c.charge },
            row,
            f,
            temp,
            rp,
            tau: rp * c.rc,
            p,
            blocked: margin < 0.,
        };
        let (mut z, mut v, throughput, total, curtailed) = self.state;
        if z < c.reserve {
            return None;
        }
        let (mut time, mut ah, mut heat, mut spill, mut steps, mut cv) = (0., 0., 0., 0., 0, 0);
        let mut capability = f64::INFINITY;
        let dt = end - self.last;
        while time < dt {
            if steps >= 4096 {
                return None;
            }
            let a = m.current(z, v)?;
            let mut h = dt - time;
            let tol = (h * 1e-9).clamp(1e-10, 1e-5);
            let mut left = 0.;
            let mut right = None;
            loop {
                if time + h <= time {
                    return None;
                }
                let (_, mean, _) = m.relax(v, a.i, h);
                let mid = (z - a.i * h / (2. * c.q)).clamp(0., 1.);
                let b = m.current(mid, mean)?;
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
                let raw = z - i * h / c.q;
                let next = raw.clamp(0., 1.);
                let last = m.current(next, w)?;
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
                        return None;
                    }
                    continue;
                }
                if !event {
                    if let Some(hi) = right {
                        left = h;
                        h = if hi - h <= tol { hi } else { (h + hi) / 2. };
                        if h <= left {
                            return None;
                        }
                        continue;
                    }
                }
                if next < c.reserve {
                    return None;
                }
                let delivered = if a.mode == Mode::Power {
                    p
                } else if a.mode == Mode::Cv {
                    i * c.max_v
                } else {
                    i * (m.properties((z + next) / 2.).0 - avg) - i * i * b.r
                };
                let gap = (p - delivered) * scale * h / 3600.;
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
        let next = (z, v, throughput + ah, total + heat, curtailed + spill);
        if ![z, v, next.2, next.3, next.4, capability]
            .iter()
            .all(|x| x.is_finite())
        {
            return None;
        }
        if net < 0. {
            self.temperature_margin = Some(self.temperature_margin.unwrap_or(margin).min(margin));
            self.capability = Some(self.capability.unwrap_or(capability).min(capability));
        }
        self.commit(next, end);
        match steps {
            1 => self.pieces.0 += 1,
            2..=8 => self.pieces.1 += 1,
            9..=32 => self.pieces.2 += 1,
            _ => self.pieces.3 += 1,
        }
        match cv {
            0 => self.histogram.0 += 1,
            1 => self.histogram.1 += 1,
            2..=8 => self.histogram.2 += 1,
            9..=32 => self.histogram.3 += 1,
            _ => self.histogram.4 += 1,
        }
        Some(heat / dt)
    }
}
pub(crate) mod bus;
