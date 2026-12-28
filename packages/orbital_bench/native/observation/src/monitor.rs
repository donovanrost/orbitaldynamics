//! Passive diagnostics for one-second wheel packets. No plant or recovery state.
use crate::Feedback;

#[derive(Clone, Copy, Default, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum Precision {
    #[default]
    Like,
    Precise,
}

pub const DELTA: f64 = 1e-4;
impl Precision {
    pub fn rotor(self) -> f64 {
        match self {
            Self::Like => DELTA,
            Self::Precise => 1e-5,
        }
    }
    pub fn current(self) -> f64 {
        2. * self.rotor()
    }
}

/// Shares the primary packet's stamps. Each bit covers the preceding hold.
#[derive(Clone, Copy, Debug, Default)]
pub struct Drive {
    pub impulse: [f64; 4],
    pub inhibited: u8,
}

/// Wheel masks in primary residual, rotor residual, cross-check, current, limit order.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Indications {
    pub alarm: [u8; 5],
    pub covered: [u8; 5],
}

type Values = [f64; 4];

#[derive(Default)]
pub(crate) struct Monitor {
    primary: Option<Values>,
    rotor: Option<Values>,
    pub(crate) indications: Indications,
    pub(crate) published: Values,
    precision: Precision,
}

fn current(packet: Option<&Feedback>, now: u64) -> Option<Values> {
    let p = packet?;
    (p.valid && p.sample == now && p.arrival == now && p.value.iter().all(|v| v.is_finite()))
        .then_some(p.value)
}

fn residual(new: Values, old: Values, u: Values, threshold: f64) -> u8 {
    let mut mask = 0;
    for i in 0..4 {
        mask |= (((new[i] - old[i] - u[i]).abs() > threshold + 1e-15) as u8) << i;
    }
    mask
}

impl Monitor {
    pub(crate) fn new(precision: Precision) -> Self {
        Self {
            precision,
            ..Self::default()
        }
    }

    pub(crate) fn sample(&mut self, t: &crate::Tick) {
        let mut out = Indications::default();
        let a = current(t.feedback.as_ref(), t.now);
        let b = current(t.rotor.as_ref(), t.now);
        let u = self.published;
        let delta = self.precision.rotor();
        if let (Some(new), Some(old)) = (a, self.primary) {
            out.covered[0] = 15;
            out.alarm[0] = residual(new, old, u, 2. * DELTA);
        }
        if let (Some(new), Some(old)) = (b, self.rotor) {
            out.covered[1] = 15;
            out.alarm[1] = residual(new, old, u, 2. * delta);
        }
        if let (Some(x), Some(y)) = (a, b) {
            out.covered[2] = 15;
            out.alarm[2] = residual(x, y, [0.; 4], DELTA + delta);
        }
        if a.is_some()
            && t.now != 0
            && let Some(d) = &t.drive
        {
            if d.impulse.iter().all(|v| v.is_finite()) {
                out.covered[3] = 15;
                out.alarm[3] = residual(d.impulse, u, [0.; 4], self.precision.current());
            }
            out.covered[4] = 15;
            out.alarm[4] = d.inhibited & 15;
        }
        self.primary = a;
        self.rotor = b;
        self.indications = out;
    }
}
