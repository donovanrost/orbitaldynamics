//! Unregulated DET. Keep the arithmetic aligned with Battery.Bus. The field
//! is frozen for one interval, the battery state evolves within its pieces.
use super::{at, bracket, Batch, Cell, Interval, Mode, Point, State};
use crate::{
    decode,
    electrical::{root, Direct, Field},
    geometry, grid, motion, Binary, Handle, Model, Pose, Stop,
};

#[derive(Clone, Copy, PartialEq)]
enum Regime {
    Blocked,
    Cc,
    Cv,
    Coupled,
    Shortfall,
}
#[derive(Clone, Copy)]
struct Sample {
    i: f64,
    v: f64,
    r: f64,
    h: f64,
    d: f64,
    q: f64,
}
struct Operating {
    p: Sample,
    mode: Regime,
    latch: usize,
    j: usize,
    entropy: f64,
}
impl Operating {
    fn key(&self) -> (Regime, usize, usize, bool) {
        (self.mode, self.latch, self.j, self.p.i > 0.)
    }
}
struct Bus<'a> {
    m: Interval<'a>,
    field: &'a Field,
    load: f64,
    groups: &'a [f64],
}
impl Bus<'_> {
    fn sample(&self, x: f64, r: f64, i: f64, watts: f64) -> Sample {
        let c = self.m.cell;
        let v = c.ns * (x - r * i);
        let (a, d, q) = self.field.current(v);
        let dv = -c.ns * r;
        Sample {
            i,
            v,
            r,
            h: v * (a + c.np * i) - watts,
            d: dv * (a + c.np * i) + v * (dv * d + c.np),
            q: dv * dv * (2. * d + v * q) + 2. * c.np * dv,
        }
    }
    // H is strictly concave between switches. Search for the first rising
    // zero, keeping the global maximum for the infeasible case.
    fn scan(&self, x: f64, r: f64, mut a: f64, hi: f64, watts: f64, mut best: Sample) -> Sample {
        let f = |i| self.sample(x, r, i, watts);
        if self.field.edges.first().is_none_or(|v| *v <= 0.) {
            let peak = f((x / (2. * r)).clamp(a, hi));
            if peak.h < 0. {
                return if peak.h > best.h { peak } else { best };
            }
            if peak.h == 0. {
                return peak;
            }
            let p = watts / (self.m.cell.ns * self.m.cell.np);
            let i = 2. * p / (x + (x * x - 4. * r * p).max(0.).sqrt());
            return Sample { h: 0., ..f(i) };
        }
        let cuts = self
            .field
            .edges
            .iter()
            .map(|&v| (x - v / self.m.cell.ns) / r);
        for b in cuts.filter(|&i| i < hi).chain([hi]) {
            if b <= a {
                continue;
            }
            let right = f(b);
            let pad = (b - a) * 1e-12;
            let peak = if right.h >= 0. || f(b - pad).d >= 0. {
                right
            } else if f(a + pad).d <= 0. {
                f(a)
            } else {
                f(root(a, b, (a + b) * 0.5, |i| {
                    let p = f(i);
                    (p.d, p.q)
                }))
            };
            if peak.h >= 0. {
                if peak.h == 0. && peak.d >= 0. {
                    return peak;
                }
                let i = root(a, peak.i, a, |i| {
                    let p = f(i);
                    (-p.h, -p.d)
                });
                return Sample { h: 0., ..f(i) };
            }
            if peak.h > best.h {
                best = peak
            }
            a = b;
        }
        best
    }
    fn point(&self, z: f64, v: f64, mut latch: usize) -> Option<Operating> {
        let m = &self.m;
        let c = m.cell;
        let (u, rc, entropy, j) = m.properties(z);
        let rd = Interval {
            rs: &c.discharge,
            ..*m
        }
        .properties(z)
        .1;
        let x = u - v;
        if x <= 0. {
            return None;
        }
        let cv = (c.max_v - x) / rc;
        let a = if z >= 1. || m.blocked {
            0.
        } else {
            -c.charge_a
        };
        let b = if z <= 0. || m.temp < c.dw.0 || m.temp > c.dw.1 {
            0.
        } else {
            c.discharge_a
        };
        // Open voltage can cross a directional cutoff without forcing current.
        let lo = a.max((-cv).min(0.));
        let hi = b.min(((x - c.min_v) / rd).max(0.));
        let mut watts = self
            .groups
            .get(..latch)?
            .iter()
            .fold(self.load, |p, w| p - w);
        loop {
            let mut p = self.sample(x, rc, lo, watts);
            let mode = if p.h >= 0. {
                if lo == 0. {
                    Regime::Blocked
                } else if cv < c.charge_a {
                    Regime::Cv
                } else {
                    Regime::Cc
                }
            } else {
                if lo < 0. {
                    p = self.scan(x, rc, lo, 0., watts, p)
                }
                if p.h < 0. && hi > 0. {
                    p = self.scan(x, rd, 0., hi, watts, p)
                }
                if p.h >= 0. {
                    Regime::Coupled
                } else if let Some(w) = self.groups.get(latch) {
                    watts -= w;
                    latch += 1;
                    continue;
                } else {
                    Regime::Shortfall
                }
            };
            return Some(Operating {
                p,
                mode,
                latch,
                j,
                entropy,
            });
        }
    }
}
#[derive(rustler::NifMap)]
struct Summary {
    batch: Batch,
    latch: usize,
    shed: Vec<f64>,
    total: f64,
    worst: f64,
    reserve_low: f64,
    min_v: f64,
    max_v: f64,
    first: Option<(f64, f64, f64, f64, Vec<f64>)>,
}
impl Summary {
    fn advance(&mut self, bus: &Bus, end: f64, shed: &mut [f64]) -> Option<()> {
        let m = &bus.m;
        let c = m.cell;
        let scale = c.ns * c.np;
        let (mut z, mut v, throughput, total, curtailed) = self.batch.state;
        let mut low = z;
        let mut a = bus.point(z, v, self.latch)?;
        let (mut min_v, mut max_v) = (a.p.v, a.p.v);
        shed.fill(0.);
        let dt = end - self.batch.last;
        let (mut time, mut heat, mut ah, mut spill, mut steps) = (0., 0., 0., 0., 0);
        while time < dt {
            if steps >= 4096 || a.mode == Regime::Shortfall {
                return None;
            }
            let mut h = dt - time;
            let tol = (h * 1e-9).clamp(1e-10, 1e-5);
            let (mut lo, mut hi) = (0., None);
            loop {
                if time + h <= time {
                    return None;
                }
                let (_, mean, _) = m.relax(v, a.p.i, h);
                let b = bus.point((z - a.p.i * h / (2. * c.q)).clamp(0., 1.), mean, a.latch)?;
                let (i, w, loss) = if a.mode == Regime::Cv {
                    let start = Point {
                        i: a.p.i,
                        r: a.p.r,
                        j: a.j,
                        e: a.entropy,
                        mode: Mode::Cv,
                        available: 0.,
                    };
                    let (predicted, _, _) = m.taper(v, &start, a.p.r, h);
                    let r = m
                        .properties((z - predicted * h / (2. * c.q)).clamp(0., 1.))
                        .1;
                    m.taper(v, &start, r, h)
                } else {
                    let (w, _, heat) = m.relax(v, b.p.i, h);
                    (b.p.i, w, b.p.i * b.p.i * b.p.r * h + heat)
                };
                let raw = z - i * h / c.q;
                let next = raw.clamp(0., 1.);
                let last = bus.point(next, w, a.latch.max(b.latch))?;
                let event = a.key() != b.key() || a.key() != last.key() || raw != next;
                if event && h - lo > tol {
                    hi = Some(h);
                    h = (lo + h) * 0.5;
                    continue;
                }
                if !event {
                    if let Some(right) = hi {
                        lo = h;
                        h = if right - h <= tol {
                            right
                        } else {
                            (right + h) * 0.5
                        };
                        if h <= lo {
                            return None;
                        }
                        continue;
                    }
                }
                if next < c.reserve || b.p.h < 0. || last.p.h < 0. {
                    return None;
                }
                let shunt = match a.mode {
                    Regime::Cv => (a.p.h + a.p.v * c.np * (i - a.p.i)).max(0.),
                    Regime::Coupled => 0.,
                    _ => b.p.h.max(0.),
                };
                for (wh, power) in shed.iter_mut().zip(bus.groups).take(a.latch) {
                    *wh += power * h / 3600.
                }
                heat += (loss - i * m.temp * b.entropy * h) * scale;
                ah += i.abs() * c.np * h / 3600.;
                spill += shunt * h / 3600.;
                low = low.min(next);
                min_v = min_v.min(last.p.v);
                max_v = max_v.max(last.p.v);
                z = next;
                v = w;
                a = last;
                time += h;
                steps += 1;
                break;
            }
        }
        let next = (z, v, throughput + ah, total + heat, curtailed + spill);
        if ![z, v, next.2, next.3, next.4, min_v, max_v]
            .iter()
            .all(|x| x.is_finite())
        {
            return None;
        }
        let amount = shed.iter().sum::<f64>();
        if amount > 0. && self.first.is_none() {
            self.first = Some((self.batch.last, end, low, amount, shed.to_vec()))
        }
        self.total += amount;
        self.worst = self.worst.max(amount);
        for (s, &w) in self.shed.iter_mut().zip(shed.iter()) {
            *s += w
        }
        self.min_v = self.min_v.min(min_v);
        self.max_v = self.max_v.max(max_v);
        self.latch = a.latch;
        self.reserve_low = self.reserve_low.min(low);
        self.batch.commit(next, end);
        Some(())
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn battery_bus(
    source: Handle,
    span: grid::Span,
    boundaries: Binary,
    model: (Model, Direct, Option<crate::electrical::shadow::Scene>),
    pose: Pose,
    loads: (f64, Vec<f64>),
    initial: (Cell, State, usize, Vec<f64>, f64),
) -> Option<(Summary, Vec<f64>, usize)> {
    let source = decode(source).ok()?;
    let (model, array, mut scene) = model;
    let mut partial = 0;
    let mut field = Field::default();
    let mut sample = crate::electrical::shadow::Sample::default();
    let mut active = scene.as_ref().map(|_| array.clone());
    let (panels, command) = pose;
    let (c, state, latch, shed, total) = initial;
    let (load, groups) = loads;
    let n = c.z.len();
    let k = c.t.len();
    let temp = c.temperature?;
    if !(2..=128).contains(&n)
        || !(2..=128).contains(&k)
        || c.r1.len() != k
        || c.u.len() != n
        || c.entropy.len() != n
        || c.charge.len() != n * k
        || c.discharge.len() != n * k
        || temp < c.t[0]
        || temp > c.t[k - 1]
        || shed.len() != groups.len()
        || state.0 < c.reserve
    {
        return None;
    }
    let (row, f) = bracket(&c.t, temp);
    let rp = at(&c.r1, row, f);
    let mut acc = Summary {
        batch: Batch::new(state, span.0),
        latch,
        shed,
        total,
        worst: 0.,
        reserve_low: state.0,
        min_v: f64::MAX,
        max_v: 0.,
        first: None,
    };
    let mut interval_shed = vec![0.; groups.len()];
    let times = grid::epochs(span, &boundaries)?;
    for &end in &times[1..] {
        let Some(t) = grid::midpoint(acc.batch.last, end) else {
            acc.batch.stop = Some(Stop::EpochResolution);
            break;
        };
        let g = geometry(source.position(t)?, source.sun_position(t)?, model.radii)?;
        let rotation = match command {
            Some(cmd) => Some(motion::rotation(cmd, t)?),
            None => None,
        };
        let dt = end - acc.batch.last;
        let visible = g.visible();
        let array = if let (Some(s), Some(active)) = (&scene, &mut active) {
            s.sample(g.ray, rotation, visible > 0., &mut sample)?;
            if sample.clear() {
                &array
            } else {
                sample.direct(s, &array, active)?;
                active
            }
        } else {
            &array
        };
        let Some(()) = array.field(
            model.flux(g.range) * visible,
            g.ray,
            &panels,
            rotation,
            &mut field,
        ) else {
            acc.batch.stop = Some(Stop::SolarInput);
            break;
        };
        let m = Interval {
            cell: &c,
            rs: &c.charge,
            row,
            f,
            temp,
            rp,
            tau: rp * c.rc,
            p: 0.,
            blocked: temp < c.cw.0 || temp > c.cw.1,
        };
        if acc
            .advance(
                &Bus {
                    m,
                    field: &field,
                    load,
                    groups: &groups,
                },
                end,
                &mut interval_shed,
            )
            .is_none()
        {
            acc.batch.stop = Some(Stop::BatteryCheck);
            break;
        }
        if let Some(s) = &mut scene {
            partial += s.commit(&sample, dt) as usize
        }
    }
    Some((acc, scene.map_or_else(Vec::new, |s| s.seconds), partial))
}
