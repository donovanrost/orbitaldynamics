//! Faults act on the simulator or delivered packets, never on replay outputs.
use super::*;

#[derive(Clone, Copy, Default)]
pub(super) enum Fault {
    #[default]
    Control,
    Miss(usize),
    Delay(usize),
    Loss(usize),
    Drive(f64),
    Rotor(f64),
    Bias(f64),
    Secondary,
    Drop,
    Clock,
    Stuck(bool),
    Wide,
}

#[derive(Clone, Copy, Default)]
pub(super) struct Trial {
    pub at: usize,
    pub kick: f64,
    pub fault: Fault,
}

impl Trial {
    pub fn gain(self, k: usize) -> f64 {
        match self.fault {
            Fault::Drive(g) | Fault::Rotor(g) if k >= self.at => g,
            _ => 1.,
        }
    }
    pub fn scale(self) -> f64 {
        if matches!(self.fault, Fault::Wide) {
            1.25
        } else {
            1.
        }
    }
    pub fn perturb(self, k: usize, p: &mut Plant, h0: &mut [f64; 3]) {
        if self.kick != 0. && k == self.at {
            let dh = self.kick * CAP * (1. - 0.955565);
            let shift = product(product(p.q.0, [0., dh, 0., 0.]), inverse(p.q.0));
            for i in 0..3 {
                h0[i] += shift[i + 1];
            }
            p.rate.0[0] += dh / 5.;
        }
    }
    pub fn deliver(self, k: usize, t: &mut Tick, history: &[(Feedback, Option<Drive>)]) {
        let Some(age) = k.checked_sub(self.at) else {
            return;
        };
        match self.fault {
            Fault::Miss(n) => t.missed = age < n,
            Fault::Loss(n) if age < n => {
                t.feedback = None;
                t.drive = None;
            }
            Fault::Delay(d) if age < 5 => {
                t.feedback = (age >= d).then(|| Feedback {
                    arrival: t.now,
                    ..history[k - d].0
                });
                t.drive = if age >= d { history[k - d].1 } else { None };
            }
            Fault::Bias(b) => t.feedback.as_mut().unwrap().value[0] += b * DELTA,
            Fault::Secondary => t.rotor.as_mut().unwrap().value[0] += 5. * DELTA,
            Fault::Drop if age < 6 => t.rotor = None,
            Fault::Clock if age < 5 => {
                t.feedback.as_mut().unwrap().sample += SECOND;
                t.rotor.as_mut().unwrap().sample += SECOND;
            }
            Fault::Stuck(on) => {
                let d = t.drive.as_mut().unwrap();
                d.inhibited = (d.inhibited & !1) | u8::from(on);
            }
            _ => {}
        }
    }
}

pub(super) fn cells(b: usize, p: usize, approach: Option<usize>) -> Vec<(String, Trial)> {
    use Fault::*;
    let mut rows = Vec::new();
    let mut add = |name: String, at, fault, kick| rows.push((name, Trial { at, fault, kick }));
    add("control".into(), 0, Control, 0.);
    add("missB".into(), b, Miss(1), 0.);
    add("missP".into(), p, Miss(1), 0.);
    add("miss2P".into(), p, Miss(2), 0.);
    for (name, k) in [("B", b), ("P", p)] {
        for d in 1..=3 {
            add(format!("delay{d}{name}"), k, Delay(d), 0.);
        }
        for n in [1, 3, 6] {
            add(format!("loss{n}{name}"), k, Loss(n), 0.);
        }
    }
    if let Some(k) = approach {
        for m in [0.5, 1.5, 3., 6.] {
            add(format!("kick{m}"), k, Control, m);
        }
        for g in [0.9, 0.5, 0.] {
            add(format!("drive{g}"), k, Drive(g), 0.);
            add(format!("rotor{g}"), k, Rotor(g), 0.);
        }
        for b in [-0.5, 0.5, -1., 1., -5., 5.] {
            add(format!("bias{b}"), k, Bias(b), 0.);
            if b.abs() == 0.5 {
                add(format!("paired{b}"), k, Bias(b), 6.);
            }
        }
        add("secondary".into(), k, Secondary, 0.);
        add("drop".into(), k, Drop, 6.);
        add("clock".into(), k, Clock, 6.);
        add("off".into(), k, Stuck(false), 6.);
        add("on".into(), k, Stuck(true), 0.);
        add("wide".into(), k, Wide, 0.);
        add("wide-kick".into(), k, Wide, 6.);
    }
    rows
}
