//! Unregulated direct energy transfer. The solar field and battery share
//! one terminal voltage, so generation cannot be reduced to fixed watts.
mod replay;
use orbital_mission_analysis_battery_circuit::{
    Error, Mode, OperatingPoint as Interval, Pack, Point, State,
};
use orbital_mission_analysis_solar::electrical::{Field, root};
pub use replay::{Abort, FirstShed, Progress, Stop, Summary};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Regime {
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
struct Solution {
    p: Sample,
    mode: Regime,
    latch: usize,
    j: usize,
    entropy: f64,
}
impl Solution {
    fn operating(&self) -> Operating {
        Operating {
            cell_a: self.p.i,
            pack_v: self.p.v,
            resistance_ohm: self.p.r,
            residual_w: self.p.h,
            regime: self.mode,
            latch: self.latch,
            knot: self.j,
            entropy_v_k: self.entropy,
        }
    }
    fn key(&self) -> (Regime, usize, usize, bool) {
        (self.mode, self.latch, self.j, self.p.i > 0.)
    }
}
struct Frozen<'a> {
    m: &'a Interval<'a>,
    field: &'a Field,
    load: f64,
    groups: &'a [f64],
}
impl Frozen<'_> {
    fn sample(&self, x: f64, r: f64, i: f64, watts: f64) -> Sample {
        let c = self.m.cell();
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
            let p = watts / (self.m.cell().ns * self.m.cell().np);
            let i = 2. * p / (x + (x * x - 4. * r * p).max(0.).sqrt());
            return Sample { h: 0., ..f(i) };
        }
        let cuts = self
            .field
            .edges
            .iter()
            .map(|&v| (x - v / self.m.cell().ns) / r);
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
    fn point(&self, z: f64, v: f64, mut latch: usize) -> Result<Solution, Failure> {
        let m = self.m;
        let c = m.cell();
        let (u, rc, entropy, j) = m.properties(z);
        let rd = m.discharge_resistance(z);
        let x = u - v;
        if x <= 0. {
            return Err(Failure::Domain);
        }
        let cv = (c.max_v - x) / rc;
        let a = if z >= 1. || m.blocked() {
            0.
        } else {
            -c.charge_a
        };
        let b = if z <= 0. || m.temperature() < c.dw.0 || m.temperature() > c.dw.1 {
            0.
        } else {
            c.discharge_a
        };
        // Open voltage can cross a directional cutoff without forcing current.
        let lo = a.max((-cv).min(0.));
        let hi = b.min(((x - c.min_v) / rd).max(0.));
        let mut watts = self
            .groups
            .get(..latch)
            .ok_or(Failure::Domain)?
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
            return Ok(Solution {
                p,
                mode,
                latch,
                j,
                entropy,
            });
        }
    }
}

/// Terminal solution. Positive cell current discharges. A positive residual
/// is power available to shunt, a negative one is unmet demand.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Operating {
    pub cell_a: f64,
    pub pack_v: f64,
    pub resistance_ohm: f64,
    pub residual_w: f64,
    pub regime: Regime,
    /// Number of leading groups disconnected.
    pub latch: usize,
    pub knot: usize,
    pub entropy_v_k: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Failure {
    Domain,
    Shortfall,
    PieceLimit,
    NoProgress,
    Reserve,
    NonFinite,
}

impl core::fmt::Display for Failure {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Domain => f.write_str("outside direct bus domain"),
            Self::Shortfall => f.write_str("power shortfall"),
            Self::PieceLimit => f.write_str("direct bus piece limit reached"),
            Self::NoProgress => f.write_str("direct bus made no progress"),
            Self::Reserve => f.write_str("insufficient reserve"),
            Self::NonFinite => f.write_str("non-finite direct bus value"),
        }
    }
}

impl core::error::Error for Failure {}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Step {
    pub state: State,
    pub entry: Operating,
    pub exit: Operating,
    pub low_soc: f64,
    /// Pack voltage extrema sampled at piece boundaries.
    pub min_v: f64,
    pub max_v: f64,
    pub throughput_ah: f64,
    pub heat_j: f64,
    pub shunt_wh: f64,
    pub pieces: usize,
}

/// Fixed-temperature direct connection. Supply validated load and group
/// powers in watts, in disconnection order. Total includes all groups.
pub struct Bus<'a> {
    m: Interval<'a>,
    load: f64,
    groups: &'a [f64],
}
impl<'a> Bus<'a> {
    pub fn new(
        pack: &'a Pack,
        temperature_k: f64,
        total_w: f64,
        sheddable_w: &'a [f64],
    ) -> Result<Self, Error> {
        // Zero selects charge properties. Discharge resistance is queried separately.
        Ok(Self {
            m: pack.operating_point(temperature_k, 0.)?,
            load: total_w,
            groups: sheddable_w,
        })
    }
    fn frozen<'b>(&'b self, field: &'b Field) -> Frozen<'b> {
        Frozen {
            m: &self.m,
            field,
            load: self.load,
            groups: self.groups,
        }
    }
    /// Use a field built from validated operating strings with its descending
    /// switching voltages intact. Shortfall returns the best attainable point.
    pub fn point(
        &self,
        field: &Field,
        soc: f64,
        polarization_v: f64,
        latch: usize,
    ) -> Result<Operating, Failure> {
        Ok(self
            .frozen(field)
            .point(soc, polarization_v, latch)?
            .operating())
    }
    /// Hold the field fixed while the cell evolves. Scratch receives shed Wh
    /// per group on success. Its contents are unspecified on refusal.
    pub fn advance(
        &self,
        field: &Field,
        state: State,
        latch: usize,
        dt: f64,
        shed: &mut [f64],
    ) -> Result<Step, Failure> {
        if shed.len() != self.groups.len() || !dt.is_finite() || dt <= 0. {
            return Err(Failure::Domain);
        }
        let bus = self.frozen(field);
        let m = bus.m;
        let c = m.cell();
        let scale = c.ns * c.np;
        let (mut z, mut v) = (state.soc, state.polarization_v);
        let mut low = z;
        let mut a = bus.point(z, v, latch)?;
        let entry = a.operating();
        let (mut min_v, mut max_v) = (a.p.v, a.p.v);
        shed.fill(0.);

        let (mut time, mut heat, mut ah, mut spill, mut steps) = (0., 0., 0., 0., 0);
        while time < dt {
            if steps >= 4096 {
                return Err(Failure::PieceLimit);
            }
            if a.mode == Regime::Shortfall {
                return Err(Failure::Shortfall);
            }
            let mut h = dt - time;
            let tol = (h * 1e-9).clamp(1e-10, 1e-5);
            let (mut lo, mut hi) = (0., None);
            loop {
                if time + h <= time {
                    return Err(Failure::NoProgress);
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
                    let mid = (lo + h) * 0.5;
                    // Standalone durations may exceed the one-day mesh limit.
                    if mid >= h {
                        return Err(Failure::NoProgress);
                    }
                    hi = Some(h);
                    h = mid;
                    continue;
                }
                if !event && let Some(right) = hi {
                    lo = h;
                    h = if right - h <= tol {
                        right
                    } else {
                        (right + h) * 0.5
                    };
                    if h <= lo {
                        return Err(Failure::NoProgress);
                    }
                    continue;
                }
                if next < c.reserve {
                    return Err(Failure::Reserve);
                }
                if b.p.h < 0. || last.p.h < 0. {
                    return Err(Failure::Shortfall);
                }
                let shunt = match a.mode {
                    Regime::Cv => (a.p.h + a.p.v * c.np * (i - a.p.i)).max(0.),
                    Regime::Coupled => 0.,
                    _ => b.p.h.max(0.),
                };
                for (wh, power) in shed.iter_mut().zip(bus.groups).take(a.latch) {
                    *wh += power * h / 3600.
                }
                heat += (loss - i * m.temperature() * b.entropy * h) * scale;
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

        let state = State {
            soc: z,
            polarization_v: v,
            throughput_ah: state.throughput_ah + ah,
            heat_j: state.heat_j + heat,
            curtailed_wh: state.curtailed_wh + spill,
            ..state
        };
        if ![
            z,
            v,
            state.throughput_ah,
            state.heat_j,
            state.curtailed_wh,
            min_v,
            max_v,
        ]
        .iter()
        .all(|x| x.is_finite())
        {
            return Err(Failure::NonFinite);
        }
        Ok(Step {
            state,
            entry,
            exit: a.operating(),
            low_soc: low,
            min_v,
            max_v,
            throughput_ah: ah,
            heat_j: heat,
            shunt_wh: spill,
            pieces: steps,
        })
    }
}

#[cfg(test)]
mod tests;
