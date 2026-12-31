use crate::{dense::Segment, tableau::*, Cartesian, Dynamics, Error, History, Six, Stage};
use std::array::from_fn;
use Error::{InvalidInput, NumericalOverflow, StepSizeUnderflow};

#[derive(Debug, Clone, Copy)]
pub struct Settings {
    pub abs_position_km: f64,
    pub abs_velocity_km_s: f64,
    pub rel: f64,
    pub min_step_s: f64,
    pub max_step_s: f64,
    pub initial_step_s: Option<f64>,
    pub max_steps: u64,
    pub retain_steps: u64,
}
impl Default for Settings {
    fn default() -> Self {
        Self {
            abs_position_km: 1e-6,
            abs_velocity_km_s: 1e-9,
            rel: 1e-12,
            min_step_s: 1e-6,
            max_step_s: 300.,
            initial_step_s: None,
            max_steps: 1_000_000,
            retain_steps: 0,
        }
    }
}
impl Settings {
    fn valid(self) -> bool {
        [
            self.abs_position_km,
            self.abs_velocity_km_s,
            self.min_step_s,
            self.max_step_s,
            self.initial_step_s.unwrap_or(1.),
        ]
        .into_iter()
        .all(|v| v.is_finite() && v > 0.)
            && self.rel.is_finite()
            && self.rel >= 0.
            && self.min_step_s <= self.max_step_s
            && self.max_steps > 0
    }
    fn scales<E>(self, y: Six, z: Six) -> Result<Six, Error<E>> {
        checked(from_fn(|i| {
            let abs = if i < 3 {
                self.abs_position_km
            } else {
                self.abs_velocity_km_s
            };
            abs + self.rel * y[i].abs().max(z[i].abs())
        }))
    }
}

/// Source of an accepted step length. The first accepted step wins
/// ties in either extremum. A landing consumes the exact remaining span.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StepSource {
    Initial,
    Minimum,
    Maximum,
    Adaptive,
    Landing,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct StepLength {
    pub seconds: f64,
    pub source: StepSource,
}

impl Settings {
    // Explicit starts apply the maximum last. Adaptive growth applies
    // the minimum last. This matters when both limits are equal.
    fn proposal(self, h: f64, explicit: bool) -> StepLength {
        let source = if explicit && h.max(self.min_step_s) >= self.max_step_s {
            StepSource::Maximum
        } else if h <= self.min_step_s || self.min_step_s == self.max_step_s {
            StepSource::Minimum
        } else if h >= self.max_step_s {
            StepSource::Maximum
        } else if explicit {
            StepSource::Initial
        } else {
            StepSource::Adaptive
        };
        StepLength {
            seconds: h.clamp(self.min_step_s, self.max_step_s),
            source,
        }
    }
}

#[derive(Debug, Default, Clone, Copy, PartialEq)]
pub struct Stats {
    pub accepted: u64,
    pub rejected: u64,
    pub initial_rhs: u64,
    pub stage_rhs: u64,
    pub dense_rhs: u64,
    pub min_h: Option<StepLength>,
    pub max_h: Option<StepLength>,
}

fn finite<E>(v: f64) -> Result<f64, Error<E>> {
    v.is_finite().then_some(v).ok_or(NumericalOverflow)
}
fn checked<E>(y: Six) -> Result<Six, Error<E>> {
    y.into_iter()
        .all(f64::is_finite)
        .then_some(y)
        .ok_or(NumericalOverflow)
}
fn norm<E>(y: Six, scale: Six) -> Result<f64, Error<E>> {
    let [a, b, c, d, e, f]: Six = from_fn(|i| y[i] / scale[i]);
    finite((a * a + b * b + c * c) + (d * d + e * e + f * f))
}
fn shift<E>(y: Six, h: f64, k: Six) -> Result<Six, Error<E>> {
    checked(from_fn(|i| y[i] + h * k[i]))
}
type Stages = [Six; 16];
fn weighted(k: &Stages, row: Row) -> Six {
    let (j, w) = row[0];
    let mut result = k[j].map(|v| w * v);
    for &(j, w) in &row[1..] {
        for (dest, v) in result.iter_mut().zip(k[j]) {
            *dest += w * v;
        }
    }
    result
}

/// A free-running mesh. Sampling an interior target never moves the
/// integration node back to the emitted state. Discard after a failed trial.
pub struct Cursor<'a, D> {
    dynamics: D,
    settings: Settings,
    origin: f64,
    duration: f64,
    stops: &'a [f64],
    node: f64,
    y: Six,
    first: Option<Six>,
    proposal: StepLength,
    stats: Stats,
    segment: Option<Segment>,
    history: History,
    margins: Option<[f64; 3]>,
    failed: bool,
}

impl<'a, D: Dynamics> Cursor<'a, D> {
    /// Hard stops are sorted elapsed seconds strictly inside the arc.
    /// Repeated stops after projection are harmless. No derivative reset
    /// occurs at these stops, so do not use them to model discontinuities.
    pub fn new(
        dynamics: D,
        initial: Cartesian,
        origin: f64,
        duration: f64,
        settings: Settings,
        stops: &'a [f64],
    ) -> Result<Self, Error<D::Error>> {
        let y = initial.components();
        if !origin.is_finite()
            || !duration.is_finite()
            || duration < 0.
            || !settings.valid()
            || !y.into_iter().all(f64::is_finite)
            || !stops.is_sorted()
            || stops.iter().any(|&x| !(x > 0. && x < duration))
        {
            return Err(InvalidInput);
        }
        Ok(Self {
            dynamics,
            settings,
            origin,
            duration,
            stops,
            node: 0.,
            y,
            first: None,
            proposal: StepLength {
                seconds: 0.,
                source: StepSource::Adaptive,
            },
            stats: Stats::default(),
            segment: None,
            history: History::new(initial),
            margins: None,
            failed: false,
        })
    }
    pub fn stats(&self) -> Stats {
        self.stats
    }
    pub fn history(&self) -> Option<&History> {
        (self.settings.retain_steps > 0).then_some(&self.history)
    }
    /// Sorted elapsed seconds, allowing duplicates and partial output grids.
    pub fn sample(&mut self, target: f64) -> Result<Cartesian, Error<D::Error>> {
        if self.failed || !(target >= self.history.end && target <= self.duration) {
            return Err(InvalidInput);
        }
        self.failed = true;
        while self.node < target {
            while self.stops.first().is_some_and(|&s| s <= self.node) {
                self.stops = &self.stops[1..];
            }
            let stop = self.stops.first().copied().unwrap_or(self.duration);
            self.advance(stop, target)?;
        }
        let out = if self.node == target {
            self.y.into()
        } else {
            self.segment
                .as_ref()
                .ok_or(InvalidInput)?
                .eval(target)
                .ok_or(NumericalOverflow)?
        };
        self.history.end = target;
        self.history.last = out;
        self.failed = false;
        Ok(out)
    }

    fn rhs(&self, t: f64, y: Six) -> Result<Six, Error<D::Error>> {
        let stage = Stage {
            model_seconds: finite(t)?,
            state: y.into(),
        };
        let [x, y, z] = self.dynamics.acceleration(stage).map_err(Error::Force)?;
        let [u, v, w] = stage.state.velocity_km_s;
        checked([u, v, w, x, y, z])
    }

    fn start(&mut self, t: f64, remaining: f64) -> Result<Six, Error<D::Error>> {
        let s = self.settings;
        let k = self.rhs(t, self.y)?;
        self.stats.initial_rhs += 1;
        self.proposal = if let Some(h) = s.initial_step_s {
            s.proposal(h, true)
        } else {
            let scales = s.scales(self.y, self.y)?;
            let d0 = (norm(self.y, scales)? / 6.).sqrt();
            let d1 = (norm(k, scales)? / 6.).sqrt();
            let h0 = if d0.min(d1) < 1e-5 {
                1e-6
            } else {
                finite(0.01 * d0 / d1)?
            }
            .min(s.max_step_s)
            .min(remaining);
            let k1 = self.rhs(t + h0, shift(self.y, h0, k)?)?;
            self.stats.initial_rhs += 1;
            let d2 = finite((norm(from_fn(|i| k1[i] - k[i]), scales)? / 6.).sqrt() / h0)?;
            let d = d1.max(d2);
            let h1 = if d <= 1e-15 {
                1e-6_f64.max(h0 * 0.001)
            } else {
                (0.01 / d).powf(std::hint::black_box(0.125))
            };
            s.proposal((100. * h0).min(h1), false)
        };
        Ok(k)
    }

    fn extension(
        &self,
        k: &mut Stages,
        t: f64,
        h: f64,
        end: f64,
        next: Six,
    ) -> Result<Segment, Error<D::Error>> {
        for j in 13..16 {
            k[j] = self.rhs(t + h * C[j], shift(self.y, h, weighted(k, A[j]))?)?;
        }
        let weights = [DENSE0, DENSE1, DENSE2, DENSE3].map(|row| weighted(k, row));
        Segment::new((self.node, end), h, self.y, next, k[0], k[12], weights)
            .ok_or(NumericalOverflow)
    }

    fn margins_at(
        &self,
        elapsed: f64,
        state: Cartesian,
    ) -> Result<Option<[f64; 3]>, Error<D::Error>> {
        let stage = Stage {
            model_seconds: finite(self.origin + elapsed)?,
            state,
        };
        let values = self
            .dynamics
            .switching_margins(stage)
            .map_err(Error::Force)?;
        if values.is_some_and(|m| !m.into_iter().all(f64::is_finite)) {
            return Err(NumericalOverflow);
        }
        Ok(values)
    }

    fn advance(&mut self, mut stop: f64, target: f64) -> Result<(), Error<D::Error>> {
        let s = self.settings;
        let mut remaining = stop - self.node;
        let t = finite(self.origin + self.node)?;
        let mut k = [[0.; 6]; 16];
        k[0] = match self.first {
            Some(k) => k,
            None => self.start(t, remaining)?,
        };
        let mut retry = false;
        loop {
            let step = if finite(self.node + 1.01 * self.proposal.seconds)? >= stop {
                StepLength {
                    seconds: remaining,
                    source: StepSource::Landing,
                }
            } else {
                self.proposal
            };
            let h = step.seconds;
            let end = if h == remaining { stop } else { self.node + h };
            if self.stats.accepted + self.stats.rejected >= s.max_steps {
                return Err(Error::MaxStepsExceeded);
            }
            if end <= self.node || (h < s.min_step_s && h < remaining) {
                return Err(StepSizeUnderflow);
            }
            for j in 1..12 {
                k[j] = self.rhs(t + h * C[j], shift(self.y, h, weighted(&k, A[j]))?)?;
            }
            let next = shift(self.y, h, weighted(&k, A[12]))?;
            let scales = s.scales(self.y, next)?;
            let e5 = norm(weighted(&k, ERR5), scales)?;
            let e3 = norm(weighted(&k, ERR3), scales)?;
            let err = if e5 == 0. {
                0.
            } else {
                finite(h * e5 / finite(6. * (e5 + 0.01 * e3))?.sqrt())?
            };
            let factor = if err == 0. {
                6.
            } else {
                finite(0.9 * err.powf(std::hint::black_box(-0.125)))?.clamp(1. / 3., 6.)
            };
            if err > 1. {
                if h <= s.min_step_s {
                    return Err(StepSizeUnderflow);
                }
                self.stats.rejected += 1;
                self.stats.stage_rhs += 11;
                self.proposal = s.proposal(h * factor, false);
                retry = true;
                continue;
            }
            k[12] = self.rhs(self.origin + end, next)?;
            let before = match self.margins {
                Some(m) => Some(m),
                None => self.margins_at(self.node, self.y.into())?,
            };
            if let Some(left) = before {
                let right = self.margins_at(end, next.into())?.ok_or(InvalidInput)?;
                let candidates = crate::contact::candidates(left, right)?;
                if candidates.iter().any(Option::is_some) {
                    // This probe is separate from the retained extension. Preserve
                    // both sets of evaluations even when no interior root survives.
                    let probe = self.extension(&mut k, t, h, end, next)?;
                    self.stats.dense_rhs += 3;
                    let root =
                        crate::contact::first(candidates, (self.node, left), (end, right), |at| {
                            let state = probe
                                .eval_fraction((at - self.node) / h)
                                .ok_or(NumericalOverflow)?;
                            self.margins_at(at, state)?.ok_or(InvalidInput)
                        })?;
                    if let Some(root) = root {
                        self.stats.stage_rhs += 12;
                        stop = root;
                        remaining = stop - self.node;
                        self.proposal = StepLength {
                            seconds: remaining,
                            source: StepSource::Landing,
                        };
                        retry = false;
                        continue;
                    }
                }
                self.margins = Some(right);
            }
            if s.retain_steps > 0 && self.stats.accepted >= s.retain_steps {
                return Err(Error::RetainedStepLimit);
            }
            self.segment = if s.retain_steps > 0 || target < end {
                let segment = self.extension(&mut k, t, h, end, next)?;
                if s.retain_steps > 0 {
                    self.history.push(&segment);
                }
                self.stats.dense_rhs += 3;
                Some(segment)
            } else {
                None
            };
            let stats = &mut self.stats;
            stats.accepted += 1;
            stats.stage_rhs += 12;
            if stats.min_h.is_none_or(|prev| h < prev.seconds) {
                stats.min_h = Some(step);
            }
            if stats.max_h.is_none_or(|prev| h > prev.seconds) {
                stats.max_h = Some(step);
            }
            self.node = end;
            self.y = next;
            self.first = Some(k[12]);
            let growth = if retry { factor.min(1.) } else { factor };
            self.proposal = s.proposal(finite(h * growth)?, false);
            return Ok(());
        }
    }
}
