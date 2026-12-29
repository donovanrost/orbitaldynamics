//! Truth-side checks. The fixed plan has a single complete resource trace.
use super::*;
use candidate::Sample;
use shadow::layout::{GROWTH, SAMPLES, SPEED};
fn norm(v: V) -> f64 {
    v.into_iter().map(|x| x * x).sum::<f64>().sqrt()
}
fn angle(q: [f64; 4]) -> f64 {
    (2. * norm([q[1], q[2], q[3]]).atan2(q[0].abs())).to_degrees() * 1e6
}
fn speed(p: Plant) -> f64 {
    norm(p.rate.0).to_degrees() * 1e6
}
#[derive(Default)]
pub(super) struct Score {
    pub(super) last: Option<(crosscheck::Status, u16)>,
    pub(super) admitted: bool,
    pub(super) coasts: usize,

    acquired: [Option<usize>; 4],
    gap_errors: [usize; 3],
    forecast: candidate::Forecast,
    valid_holds: usize,
    rate_miss: usize,
    pose_miss: usize,
    ratios: [[f64; 3]; 2],
    first_window: Option<usize>,
    first_drift: Option<usize>,
    lag_miss: usize,
    valid: usize,
    miss: usize,
    over: usize,
    basis: usize,
    coincident: [usize; 3],
    alarms: usize,
    delay: Option<usize>,
    exposure: usize,
    suppressed: usize,
    recovered: Option<usize>,
    active: Option<usize>,
    peak: f64,
    decision: [usize; 2],
    knowledge: [usize; 2],
    covered: [usize; 2],
    tracking: [usize; 2],
    ake: [f64; 2],
    k: [u64; 2],
    terms: [u64; 3],
    drift: [u64; 11],
    coasting: bool,
    drift_checks: usize,
    drift_miss: usize,
    windows: [usize; 3],
    checks: usize,
    unresolved: usize,
    ape: bool,
    bound: [f64; 3],
    first: Option<usize>,
}
fn word(frame: &shadow::Frame, i: usize) -> u64 {
    u64::from_le_bytes(frame[i..i + 8].try_into().unwrap())
}

// Compare the true trajectory against the increasing quadratic and linear
// envelopes. Refine only when an endpoint test cannot resolve the interval.
fn screen(p: Plant, u: [f64; 4], t: f64, dt: f64, b: [f64; 3], depth: u8) -> [u8; 3] {
    let [x, w, a] = b;
    let limits = [x + w * t + a * t * t / 2., w + a * t, 50000.];
    let acc = norm([u[0], u[1], u[2] + u[3]]).to_degrees() * 1e6 / 5.;
    let v = speed(p);
    let q = angle(p.q.0);
    let mut end = p;
    end.advance(&Array, u, dt, 1, f64::sqrt, |_, _, _| {});
    let next = t + dt;
    let far = [x + w * next + a * next * next / 2., w + a * next, 50000.];
    let qe = angle(end.q.0);
    let upper = q + dt * (v + acc * dt / 2.);
    let mut status = from_fn(|i| {
        let (start, finish, max) = if i == 1 {
            (v, speed(end), v + dt * acc)
        } else {
            (q, qe, upper)
        };
        if start > limits[i] || finish > far[i] || (i == 2 && start.max(finish) >= 50000.) {
            2
        } else if max < limits[i] {
            0
        } else {
            1
        }
    });
    if depth > 0 && status.contains(&1) {
        let mut mid = p;
        mid.advance(&Array, u, dt / 2., 1, f64::sqrt, |_, _, _| {});
        let l = screen(p, u, t, dt / 2., b, depth - 1);
        let r = screen(mid, u, t + dt / 2., dt / 2., b, depth - 1);
        for i in 0..3 {
            if status[i] == 1 {
                status[i] = l[i].max(r[i])
            }
        }
    }
    status
}

impl Score {
    pub(super) fn observe(
        &mut self,
        c: Cell,
        k: usize,
        p: Plant,
        s: &Sample,
        fused: Option<u64>,
        frame: Option<&shadow::Frame>,
    ) {
        let valid = s.estimate.message.valid;
        if let Some(status) = s.status {
            if k == 300 {
                self.admitted = status == crosscheck::Status::Checked;
            }
            self.last = Some((status, s.since));
            self.coasts += usize::from(status == crosscheck::Status::Coast);
            if status.failed() {
                assert!(!valid);
            }
        }
        let [a, b, d, e] = p.q.0;
        let ake = angle(product([a, -b, -d, -e], s.tick.estimate.attitude.0));
        let bound = s.tick.bound_udeg;
        let u = c.applied(k, s.output.command.limited);
        let wheel = s.tick.feedback.unwrap().value;
        assert_eq!(wheel[..2], p.h[..2]);
        assert!((wheel[2] + wheel[3] - p.h[2] - p.h[3]).abs() < 1e-15);
        let rate_error =
            norm(from_fn(|i| s.tick.estimate.body_rate.0[i] - p.rate.0[i])).to_degrees() * 1e6;
        for (i, ok) in [valid, s.output.mode == Mode::Active]
            .into_iter()
            .enumerate()
        {
            if ok {
                self.acquired[i].get_or_insert(k);
                if c.trial.reset && k >= 300 {
                    self.acquired[i + 2].get_or_insert(k - 300);
                }
            }
        }
        // The initial total momentum is zero and checked at each sample,
        // so the Euler cross term vanishes. No stops in this experiment.
        assert!(p.h.into_iter().zip(u).all(|(h, cmd)| (h + cmd).abs() < 0.2));
        let outside = norm(p.rate.0) > 0.01 || norm([u[0], u[1], u[2] + u[3]]) / 5. > 0.011;
        let gap = (c.onset..c.onset + c.loss).contains(&k);
        if valid {
            assert!(s.estimate.bound_udeg <= 15000 && s.tick.now - fused.unwrap() <= 12 * SECOND);
            self.valid += 1;
            self.basis += outside as usize;
            self.over += (ake > 15000.) as usize;
            if ake > bound as f64 {
                self.miss += 1;
                self.first.get_or_insert(k);
                self.coincident[0] += outside as usize;
            }
        } else {
            assert_eq!(u, [0.; 4]);
            assert_eq!(s.output.mode, Mode::Invalid);
        }
        if s.paired.alarm {
            self.alarms += 1;
            if gap {
                self.delay.get_or_insert(k - c.onset);
            }
        }
        if gap {
            if valid {
                self.gap_errors[0] += usize::from(ake > bound as f64);
                self.gap_errors[1] += usize::from(ake > 15000.);
                self.gap_errors[2] = self.gap_errors[2].max(rate_error.ceil() as usize);
            }
            self.exposure += valid as usize;
            self.suppressed += (!valid) as usize;
        }
        if k >= c.onset {
            self.peak = self.peak.max(angle(p.q.0));
        }
        if k >= c.onset + c.loss {
            let n = k - (c.onset + c.loss) + 1;
            if valid {
                self.recovered.get_or_insert(n);
            }
            if s.output.mode == Mode::Active {
                self.active.get_or_insert(n);
            }
        }
        if let Some(frame) = frame {
            let i = usize::from(k == 360);
            let (coverage, decision) = s.output.assessment.unwrap();
            assert_eq!(coverage, Coverage::Covered);
            assert_eq!(decision.unknown & 4 != 0, !valid);
            assert_eq!(decision.limits[3], 15000);
            self.forecast = s.forecast;
            self.decision[i] = decision.outcome as usize;
            self.covered[i] = valid as usize;
            self.knowledge[i] = (valid && bound <= 15000) as usize;
            self.ake[i] = ake;
            self.k[i] = bound;
            let x = word(frame, SAMPLES + 88) + bound;
            let w = word(frame, SPEED);
            let g = word(frame, GROWTH);
            self.bound = if valid {
                [x as f64, w as f64, g as f64]
            } else {
                [1e20, 1e20, 0.]
            };
            if valid {
                assert_eq!(decision.margins[3], 50000 - i128::from(x + 10 * w + 50 * g));
            }
            self.tracking[i] = (valid && decision.margins[3] > 0) as usize;
            if i == 0 && s.status.is_some() {
                self.coasting = valid;
            }
            if i == 1 {
                self.terms = [x, 10 * w, 50 * g];
                self.drift = s.forecast.drift;
                self.coasting = valid;
            } else {
                assert_ne!(decision.outcome, shadow::Outcome::Execute);
            }
        }
        let first_window = s.status.is_some() && (301..=310).contains(&k);
        if (first_window || k > 360) && self.coasting {
            self.coasting = (s.status.is_none() || valid)
                && s.estimate.event == control::estimator::Event::Coast;
            if self.coasting {
                self.drift_checks += 1;
                let start = if first_window { 300 } else { 360 };
                if ake > self.forecast.drift[k - start] as f64 {
                    self.first_drift.get_or_insert(k);
                    self.drift_miss += 1;
                    self.coincident[1] += outside as usize;
                }
            }
        }
        if (300..310).contains(&k) || (360..370).contains(&k) {
            let i = usize::from(k >= 360);
            let t = (k - 300 - i * 60) as f64;
            let mut state = p;
            let mut worst = [0; 3];
            if self.covered[i] == 1 && valid {
                self.valid_holds += 1;
                self.rate_miss += usize::from(rate_error > self.forecast.rate as f64);
                self.pose_miss += usize::from(ake > self.forecast.knowledge(t as usize) as f64);
                let acceleration = norm([u[0], u[1], u[2] + u[3]]).to_degrees() * 1e6 / 5.;
                self.lag_miss += usize::from(self.forecast.settled && acceleration > 10000.);
            }
            for j in 0..=8 {
                if self.covered[i] == 1 {
                    let [x, w, a] = self.bound;
                    let v = speed(state);
                    let elapsed = t + j as f64 / 8.;
                    let ratios = &mut self.ratios[i];
                    ratios[0] = ratios[0].max(v / w);
                    ratios[1] = ratios[1].max(v / (w + a * elapsed));
                    ratios[2] = ratios[2].max(angle(state.q.0) / (x + 10. * w + 50. * a));
                }
                if j == 8 {
                    break;
                }
                let check = screen(state, u, t + j as f64 / 8., 0.125, self.bound, 12);
                for h in 0..3 {
                    worst[h] = worst[h].max(check[h]);
                }
                state.advance(&Array, u, 0.125, 1, f64::sqrt, |_, _, _| {});
            }
            if self.covered[i] == 1 {
                self.checks += 1;
                for (h, &v) in worst[..2].iter().enumerate() {
                    if v > 0 {
                        self.first_window.get_or_insert(k);
                    }
                    self.windows[h] += (v == 2) as usize;
                    self.coincident[2] += (v > 0 && outside) as usize;
                    self.unresolved += (v == 1) as usize;
                }
            }
            if i == 1 && worst[2] != 0 {
                self.ape = true;
                self.windows[2] += (worst[2] == 1) as usize;
            }
        }
    }
    pub(super) fn report(&self, name: &str, seed: u64, pair: bool, trial: Option<(&str, bool)>) {
        // Complete facts: clear, approved, nominal, 50,000 mWh and 50 MB
        // free before 10,000 mWh and 10 MB demand, floors 20,000 and 20 MB.
        let eligible = !self.ape && self.ake[1] <= 15000.;
        let execute = self.decision[1] == 2;
        let permissive = execute && !eligible;
        let mut line = format!("{name} {seed} {}", pair as u8);
        use std::fmt::Write;
        for v in [
            self.valid,
            self.miss,
            self.over,
            self.basis,
            self.alarms,
            self.delay.unwrap_or(999),
            self.exposure,
            self.suppressed,
            self.recovered.unwrap_or(999),
            self.active.unwrap_or(999),
            self.peak.ceil() as usize,
            self.checks,
            self.unresolved,
            self.drift_checks,
            self.drift_miss,
            usize::from(!self.ape),
            eligible as usize,
            execute as usize,
            self.first.unwrap_or(999),
        ]
        .into_iter()
        .chain(self.coincident)
        .chain(self.windows)
        .chain(self.decision)
        .chain(self.covered)
        .chain(self.knowledge)
        .chain(self.tracking)
        .chain(self.ake.map(|x| x.ceil() as usize))
        .chain(self.k.map(|x| x as usize))
        .chain(self.terms.map(|x| x as usize))
        .chain(self.drift.map(|x| x as usize))
        {
            write!(line, " {v}").unwrap();
        }
        if let Some((arm, damping)) = trial {
            write!(line, " {arm} {} {}", damping as u8, permissive as u8).unwrap();
            for n in self
                .acquired
                .map(|x| x.unwrap_or(999))
                .into_iter()
                .chain(self.gap_errors)
                .chain([
                    self.valid_holds,
                    self.rate_miss,
                    self.pose_miss,
                    self.forecast.settled as usize,
                    self.forecast.rate as usize,
                ])
                .chain(
                    self.ratios
                        .into_iter()
                        .flatten()
                        .map(|x| (x * 1e6).round() as usize),
                )
                .chain([
                    self.first_window.unwrap_or(999),
                    self.first_drift.unwrap_or(999),
                    self.lag_miss,
                ])
            {
                write!(line, " {n}").unwrap();
            }
        } else {
            assert!(!permissive);
        }
        println!("{line}");
    }
}
impl Score {
    pub(super) fn eligibility(&self) -> [bool; 2] {
        [self.ake[0] <= 15000., !self.ape && self.ake[1] <= 15000.]
    }
    pub(super) fn no_alarm(&self) -> bool {
        self.alarms == 0
    }
}

#[test]
fn nominal_availability_does_not_establish_bias_coverage() {
    let nominal = Cell {
        trial: Trial {
            design: Design::LowNoise,
            damping: true,
            reset: false,
            camera: None,
        },
        tracker: LOW.tracker,
        arw: LOW.arw,
        gm: LOW.gm,
        walk: 0.03,
        onset: 360,
        ..NOM
    };
    for (name, cell) in cells(nominal) {
        if !matches!(
            name,
            "nominal" | "alignment+" | "reset" | "common350" | "primary350"
        ) {
            continue;
        }
        let r = run(cell, 0, true);
        let s = r.score;
        assert_ne!(r.recurrence.decision[1], shadow::Outcome::Execute as usize);
        assert_eq!(s.k, r.recurrence.k);
        assert_eq!(s.drift, r.recurrence.drift);
        assert_eq!(s.ake, r.recurrence.ake);
        assert_eq!(
            s.decision[1] == shadow::Outcome::Execute as usize,
            matches!(name, "nominal" | "alignment+" | "reset")
        );
        match name {
            "nominal" => {
                assert_eq!(s.windows, [0; 3]);
                assert_eq!((s.drift_checks, s.drift_miss), (2, 0));
                assert!(s.forecast.settled && s.ake[1] <= s.k[1] as f64);
            }
            "alignment+" => assert!(!s.ape && s.ake[1] > 15000. && s.windows[0] > 0),
            "reset" => assert_eq!(s.acquired[2..], [Some(2); 2]),
            "common350" => assert_eq!((s.exposure, s.alarms, s.drift_miss), (12, 0, 9)),
            _ => assert_eq!((s.exposure, s.delay), (0, Some(0))),
        }
    }
}
