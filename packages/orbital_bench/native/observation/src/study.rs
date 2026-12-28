//! Offline simulator and scorer. Replay consumes only the recorded inbox.
use super::*;
use shadow::Outcome;
const DELTA: f64 = 1e-4;
const CAP: f64 = 0.2;
const SEEDS: u64 = 64;
struct Stream(u64);
impl Stream {
    fn draw(&mut self, bound: f64) -> f64 {
        self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
        z ^= z >> 31;
        ((z >> 11) as f64 / 4503599627370496. - 1.) * bound
    }
}

fn angle(q: [f64; 4]) -> f64 {
    (2. * q[1..]
        .iter()
        .map(|v| v * v)
        .sum::<f64>()
        .sqrt()
        .atan2(q[0].abs()))
    .to_degrees()
}
fn inverse([a, b, c, d]: [f64; 4]) -> [f64; 4] {
    [a, -b, -c, -d]
}
fn momentum(p: Plant) -> [f64; 3] {
    let [x, y, z, w] = p.h;
    let [a, b, c] = p.rate;
    let h = [0., 5. * a + x, 5. * b + y, 5. * c + z + w];
    product(product(p.q, h), inverse(p.q))[1..]
        .try_into()
        .unwrap()
}

#[derive(Clone, Copy, Debug)]
struct Load(u32, u32);
impl Load {
    fn start(self) -> Plant {
        // Half-angle sine and cosine rounded once for the pilot grid.
        let (s, c) = match self.0 {
            20 => (0.17364817766693033, 0.984807753012208),
            30 => (0.25881904510252074, 0.9659258262890683),
            45 => (0.3826834323650898, 0.9238795325112867),
            60 => (0.49999999999999994, 0.8660254037844387),
            _ => unreachable!(),
        };
        Plant {
            q: [c, s / 3., 2. * s / 3., -2. * s / 3.],
            rate: [0.; 3],
            h: [CAP * self.1 as f64 / 100., 0., 0., 0.],
        }
    }
}

mod score;
use score::{Audit, Score};

#[derive(Clone, Copy)]
enum Fault {
    Control,
    Miss(usize, usize),
    Delay(usize, usize),
    Loss(usize, usize),
}
impl Fault {
    fn deliver(self, k: usize, t: &mut Tick, history: &[Feedback]) {
        match self {
            Self::Miss(at, n) => t.missed = (at..at + n).contains(&k),
            Self::Loss(at, n) if (at..at + n).contains(&k) => t.feedback = None,
            Self::Delay(at, d) if (at..at + 5).contains(&k) => {
                t.feedback = (k >= at + d).then(|| Feedback {
                    arrival: t.now,
                    ..history[k - d]
                });
            }
            _ => {}
        }
    }
}

pub(super) fn physics(p: Plant, h0: [f64; 3]) -> f64 {
    assert!(p.h.iter().all(|x| x.abs() <= CAP));
    assert!((p.q.iter().map(|x| x * x).sum::<f64>() - 1.).abs() <= 1e-12);
    let drift = momentum(p)
        .into_iter()
        .zip(h0)
        .map(|(a, b)| (a - b).powi(2))
        .sum::<f64>()
        .sqrt();
    assert!(drift <= 1e-10, "drift {drift:e}");
    drift
}

fn run(load: Load, seed: u64, steps: usize, fault: Fault) -> (Recorder, Score) {
    let (mut rec, _, _) = Recorder::new();
    let mut p = load.start();
    let h0 = momentum(p);
    let mut score = Score {
        nominal: true,
        min_headroom: f64::INFINITY,
        ..Score::default()
    };
    let mut ended = false;
    let mut history = Vec::with_capacity(END + 1);
    let mut audit = Audit::default();
    let mut cuts = 0;
    let mut pose = Stream(seed);
    let mut rate = Stream(seed ^ 0x510e527fade682d1);
    let mut wheels = Stream(!seed);
    for k in 0..=END {
        score.drift = score.drift.max(physics(p, h0));
        let error = angle(p.q);
        if error > 0.05 {
            score.settle = k + 1;
        }
        let mut half = || pose.draw(20e-6_f64.to_radians() / 2.);
        let estimate = control::Estimate {
            attitude: product(p.q, unit([1., half(), half(), half()], f64::sqrt)),
            body_rate: p.rate.map(|x| x + rate.draw(1e-7)),
        };
        assert!(angle(product(inverse(p.q), estimate.attitude)) <= 50e-6);
        let mut t = tick(k, estimate, p.h.map(|x| x + wheels.draw(DELTA)));
        history.push(t.feedback.unwrap());
        fault.deliver(k, &mut t, &history);
        let o = rec.step(k, &t);
        let published = audit.check(&mut score, k, p, &t, &o);
        if k >= 360 {
            score.collection = score.collection.max(error);
            score.squares += error * error;
            if k == 360 {
                score.decision = error;
                score.execute = o.assessment.as_ref().unwrap().1.outcome == Outcome::Execute;
            }
        }
        if let Some((_, d)) = o.assessment {
            score.nominal &= d.outcome
                == if k == 300 {
                    Outcome::Defer
                } else {
                    Outcome::Execute
                };
        }
        if k == END {
            break;
        }
        let old = p;
        let mut impulse = [0.; 4];
        let mut work = 0.;
        p.advance(&Array, published, 1., steps, f64::sqrt, |u, r, dt| {
            for i in 0..4 {
                impulse[i] += u[i] * dt;
            }
            work += dt * r.into_iter().zip(old.rate).map(|(x, y)| x * y).sum::<f64>();
        });
        for (i, x) in impulse.into_iter().enumerate() {
            assert!((p.h[i] - old.h[i] - x).abs() <= 1e-15);
            if p.h[i].abs() == CAP && old.h[i].abs() != CAP {
                score.stops += 1;
                let time = k as f64 + (p.h[i] - old.h[i]) / published[i];
                if score.first.is_none_or(|(a, _)| time < a) {
                    score.first = Some((time, i));
                }
            }
            let cut = (published[i] - x).abs() > 1e-15;
            assert_eq!(cut, (old.h[i] + published[i]).abs() > CAP + 1e-15);
            cuts += usize::from(cut);
        }
        if work < 0. && !ended {
            if score.brake == 0 {
                score.brake = k;
            }
            let peak = p.h.map(f64::abs).into_iter().fold(0., f64::max) / CAP;
            if peak > score.peak {
                score.peak = peak;
                score.peak_tick = k;
            }
        } else if score.brake != 0 {
            ended = true;
        }
    }
    score.missing = 4 * END - score.normal - score.truncated;
    score.missed_truncations = cuts - score.truncated;
    assert_eq!(score.alarms, 0);
    rec.verify();
    (rec, score)
}

pub fn pilot() {
    for a in [20, 30, 45, 60] {
        for h in [50, 60, 70, 80] {
            let mut rows: Vec<_> = (0..SEEDS)
                .map(|s| run(Load(a, h), s, 8, Fault::Control).1)
                .collect();
            rows.sort_by(|a, b| a.peak.total_cmp(&b.peak));
            println!(
                "{a} {h} stops={} peak={:.6}/{:.6}/{:.6} settle={} nominal={} B={} P={}",
                rows.iter().filter(|x| x.stops > 0).count(),
                rows[0].peak,
                (rows[31].peak + rows[32].peak) / 2.,
                rows[63].peak,
                rows.iter().map(|x| x.settle).max().unwrap(),
                rows.iter().all(|x| x.nominal),
                rows[0].brake,
                rows[0].peak_tick
            );
        }
    }
}

fn cells(b: usize, p: usize) -> Vec<(String, Fault)> {
    let mut v = vec![
        ("control".into(), Fault::Control),
        ("missB".into(), Fault::Miss(b, 1)),
        ("missP".into(), Fault::Miss(p, 1)),
        ("miss2P".into(), Fault::Miss(p, 2)),
    ];
    for (name, k) in [("B", b), ("P", p)] {
        for d in 1..=3 {
            v.push((format!("delay{d}{name}"), Fault::Delay(k, d)));
        }
        for n in [1, 3, 6] {
            v.push((format!("loss{n}{name}"), Fault::Loss(k, n)));
        }
    }
    v
}

fn input_difference(a: &[u8], b: &[u8]) -> Option<(usize, &'static str, usize)> {
    assert_eq!(a.len(), b.len());
    assert_eq!(a[..2609], b[..2609]);
    let i = a[2609..].iter().zip(&b[2609..]).position(|(x, y)| x != y)?;
    let j = i % 227;
    let (field, start) = match j {
        0..=40 => ("tag", 0),
        41..=72 => ("pose", 41),
        73..=96 => ("rate", 73),
        97..=128 => ("wheel", 97),
        129..=144 => ("stamp", 129),
        145 => ("valid", 145),
        146 => ("miss", 146),
        _ => ("reference", 147),
    };
    Some((i / 227, field, j - start))
}

pub fn grid(dir: &str) {
    use std::time::Instant;
    let start = Instant::now();
    let full = std::env::var_os("WHEEL_GRID").is_some();
    axial(false);
    println!(
        "row id seed stops excess suppressed recovering longest bad stale parked exposed false_resume settle decision_deg peak_deg rms_deg execute eligible_cuts detected intact alarms missing missing_cuts drift us input_diff output_diff first_stop max_error min_headroom exceeds_headroom"
    );
    for (name, load) in [("margin", Load(45, 70)), ("stop", Load(60, 80))] {
        for seed in 0..if full { SEEDS } else { 1 } {
            let (base, s) = run(load, seed, 8, Fault::Control);
            let b = s.brake;
            let p = s.peak_tick.max(b + 3);
            assert!(b > 0 && p + 6 < END);
            for (label, fault) in cells(b, p) {
                let id = format!("{name}-{label}");
                let clock = Instant::now();
                let (r, x) = run(load, seed, 8, fault);
                let us = clock.elapsed().as_micros();
                let input = input_difference(&base.input, &r.input);
                let output = difference(&base.output, &r.output);
                let expected = match fault {
                    Fault::Control => None,
                    Fault::Miss(k, _) | Fault::Delay(k, _) | Fault::Loss(k, _) => Some(k),
                };
                assert_eq!(input.map(|d| d.0), expected);
                assert_eq!(output.map(|d| d.0), expected);
                if seed == 0 {
                    let (_, fine) = run(load, seed, 16, fault);
                    println!(
                        "rep {id} B={b} P={p} {input:?} {output:?} first={:?} refined={} settle={}/{}",
                        x.first,
                        x.discrete == fine.discrete,
                        x.settle,
                        fine.settle
                    );
                    fs::write(format!("{dir}/{id}.in"), r.input).unwrap();
                    fs::write(format!("{dir}/{id}.out"), r.output).unwrap();
                }
                println!(
                    "row {id} {seed} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {} {us} {input:?} {output:?} {:?} {} {} {}",
                    x.stops,
                    x.excess,
                    x.suppressed,
                    x.recovering,
                    x.longest,
                    x.bad,
                    x.stale,
                    x.parked,
                    x.exposed,
                    x.false_resume,
                    x.settle,
                    x.decision,
                    x.collection,
                    (x.squares / 11.).sqrt(),
                    x.execute,
                    x.truncated,
                    x.detected,
                    x.normal,
                    x.alarms,
                    x.missing,
                    x.missed_truncations,
                    x.drift,
                    x.first,
                    x.max_error,
                    x.min_headroom,
                    x.exceeds_headroom
                );
            }
        }
    }
    println!("elapsed {:?}", start.elapsed());
}

#[test]
#[should_panic]
fn bypassed_stop() {
    let mut p = Load(45, 70).start();
    p.h[0] = CAP + 0.001;
    physics(p, momentum(p));
}
