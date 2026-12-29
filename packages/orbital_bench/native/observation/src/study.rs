//! Offline simulator and scorer. Replay consumes only the recorded inbox.
use super::*;
use orbital_foundation_rotation::Quaternion;
use orbital_foundation_rotation::Vector3;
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

fn norm(v: [f64; 3]) -> f64 {
    v.into_iter().map(|x| x * x).sum::<f64>().sqrt()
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
    let [a, b, c] = p.rate.0;
    let h = [0., 5. * a + x, 5. * b + y, 5. * c + z + w];
    product(product(p.q.0, h), inverse(p.q.0))[1..]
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
            q: Quaternion([c, s / 3., 2. * s / 3., -2. * s / 3.]),
            rate: Vector3::ZERO,
            h: [CAP * self.1 as f64 / 100., 0., 0., 0.],
        }
    }
}

mod score;
use score::{Audit, Score};

mod trial;
use trial::{Fault, Trial, cells};
mod detection;
use detection::Detection;

pub(super) fn physics(p: Plant, h0: [f64; 3]) -> f64 {
    assert!(p.h.iter().all(|x| x.abs() <= CAP));
    assert!((p.q.0.iter().map(|x| x * x).sum::<f64>() - 1.).abs() <= 1e-12);
    let drift = momentum(p)
        .into_iter()
        .zip(h0)
        .map(|(a, b)| (a - b).powi(2))
        .sum::<f64>()
        .sqrt();
    assert!(drift <= 1e-10, "drift {drift:e}");
    drift
}

#[cfg(feature = "recording-latency")]
pub(super) mod latency;

#[derive(Default)]
struct Scratch {
    buffers: Buffers,
    history: Vec<(Feedback, Option<Drive>)>,
    discrete: Vec<(Mode, Delivery, [u8; 4], Option<Outcome>)>,
}

fn run(
    load: Load,
    seed: u64,
    steps: usize,
    trial: Trial,
    precision: Precision,
) -> (Recorder, Score) {
    simulate(load, seed, steps, trial, precision, &mut Scratch::default())
}

fn simulate(
    load: Load,
    seed: u64,
    steps: usize,
    trial: Trial,
    precision: Precision,
    scratch: &mut Scratch,
) -> (Recorder, Score) {
    let (mut rec, _) = Recorder::start(precision, &mut scratch.buffers);
    let mut p = load.start();
    let mut h0 = momentum(p);
    let mut score = Score {
        discrete: std::mem::take(&mut scratch.discrete),
        nominal: true,
        min_headroom: f64::INFINITY,
        ..Score::default()
    };
    let mut ended = false;
    let history = &mut scratch.history;
    history.clear();
    history.reserve(END + 1);
    let mut audit = Audit::default();
    let mut cuts = 0;
    let mut pose = Stream(seed);
    let mut rate = Stream(seed ^ 0x510e527fade682d1);
    let mut rotor = Stream(seed ^ 0xa54ff53a5f1d36f1);
    let mut current = Stream(seed ^ 0x3c6ef372fe94f82b);
    let mut drive = Drive::default();
    let mut wheels = Stream(!seed);
    let mut envelope = None;
    for k in 0..=END {
        score.drift = score.drift.max(physics(p, h0));
        if score.approach.is_none() && p.h.iter().any(|x| x.abs() >= 0.9 * CAP) {
            score.approach = k.checked_sub(1);
        }
        trial.perturb(k, &mut p, &mut h0);
        let error = angle(p.q.0);
        if error > 0.05 {
            score.settle = k + 1;
        }
        let mut half = || pose.draw(20e-6_f64.to_radians() / 2.);
        let estimate = control::Estimate {
            attitude: Quaternion(product(
                p.q.0,
                Quaternion([1., half(), half(), half()])
                    .normalize_with(f64::sqrt)
                    .0
                    .0,
            )),
            body_rate: Vector3(p.rate.0.map(|x| x + rate.draw(1e-7))),
        };
        assert!(angle(product(inverse(p.q.0), estimate.attitude.0)) <= 50e-6);
        let mut t = tick(
            k,
            estimate,
            p.h.map(|x| x + wheels.draw(DELTA * trial.scale())),
        );
        t.rotor = Some(Feedback {
            value: p
                .h
                .map(|x| x + rotor.draw(precision.rotor() * trial.scale())),
            ..t.feedback.unwrap()
        });
        if k > 0 {
            drive.impulse = drive
                .impulse
                .map(|x| x + current.draw(precision.current() * trial.scale()));
            t.drive = Some(drive);
        }
        history.push((t.feedback.unwrap(), t.drive));
        trial.deliver(k, &mut t, history);
        let o = rec.step(k, &t);
        let gain = trial.gain(k);
        let published = audit.check(&mut score, k, p, &t, &o, gain);
        score.detection.sample(trial, k, &t, o.indications);
        if k == 300 || k == 360 {
            envelope = Some(tracking::Envelope::initial::<Host>(&t).unwrap());
        }
        if k >= 360 {
            score.collection = score.collection.max(error);
            score.squares += error * error;
            if k == 360 {
                score.decision = error;
                score.execute = o.assessment.as_ref().unwrap().1.outcome == Outcome::Execute;
            }
        }
        if let Some((_, d)) = o.assessment {
            if k == 360 {
                if matches!(trial.fault, Fault::Drive(0.) | Fault::Rotor(0.)) {
                    assert_eq!((d.outcome, d.reasons), (Outcome::Defer, 1 << 27));
                } else {
                    assert_eq!(d.outcome, Outcome::Execute);
                }
            } else {
                assert_eq!(d.outcome, Outcome::Defer);
            }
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
        let mut demand = published;
        demand[0] *= gain;
        let motor = if matches!(trial.fault, Fault::Rotor(_)) {
            published
        } else {
            demand
        };
        drive = Drive::default();
        let mut peak_torque = 0_f64;
        p.advance(&Array, demand, 1., steps, f64::sqrt, |u, r, dt| {
            for i in 0..4 {
                impulse[i] += u[i] * dt;
                if demand[i] != 0. && u[i] == 0. {
                    drive.inhibited |= 1 << i;
                } else {
                    drive.impulse[i] += motor[i] * dt;
                }
            }
            peak_torque = peak_torque.max(norm(r.0));
            work += dt
                * r.0
                    .into_iter()
                    .zip(old.rate.0)
                    .map(|(x, y)| x * y)
                    .sum::<f64>();
        });
        if let Some(bound) = &mut envelope {
            // Independent continuous truth bound from the actual stop-split segments.
            let v = norm(old.rate.0).to_degrees() * 1e6;
            let a = (peak_torque / 5.).to_degrees() * 1e6;
            let peak = error * 1e6 + v + a / 2.;
            assert!(error * 1e6 <= bound.angle as f64 && v <= bound.speed as f64);
            assert!(a <= bound.advance().unwrap() as f64);
            assert!(peak <= bound.angle as f64 && v + a <= bound.speed as f64);
            if score.execute {
                assert!(peak < 50_000.);
            }
            if k == 309 {
                envelope = None;
            }
        }
        for (i, x) in impulse.into_iter().enumerate() {
            assert!((p.h[i] - old.h[i] - x).abs() <= 1e-15);
            if p.h[i].abs() == CAP && old.h[i].abs() != CAP {
                score.stops += 1;
                let time = k as f64 + (p.h[i] - old.h[i]) / demand[i];
                if score.first.is_none_or(|(a, _)| time < a) {
                    score.first = Some((time, i));
                }
            }
            let cut = (demand[i] - x).abs() > 1e-15;
            assert_eq!(cut, (old.h[i] + demand[i]).abs() > CAP + 1e-15);
            cuts += usize::from(cut);
            score.detection.hold(
                i,
                cut,
                old.h[i].abs() != CAP && p.h[i].abs() == CAP,
                published[i],
            );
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
    if matches!(
        trial.fault,
        Fault::Control | Fault::Miss(_) | Fault::Delay(_) | Fault::Loss(_)
    ) && trial.kick == 0.
    {
        assert_eq!(score.alarms, 0);
    }
    assert_eq!(score.detection.tests[0].hits, score.detected);
    assert_eq!(score.detection.tests[0].other, score.alarms);
    rec.verify(&mut scratch.buffers);
    (rec, score)
}

pub fn pilot() {
    for a in [20, 30, 45, 60] {
        for h in [50, 60, 70, 80] {
            let mut rows: Vec<_> = (0..SEEDS)
                .map(|s| run(Load(a, h), s, 8, Trial::default(), Precision::Like).1)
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

fn input_difference(a: &[u8], b: &[u8]) -> Option<(usize, &'static str, usize)> {
    assert_eq!(a.len(), b.len());
    assert_eq!(a[..2658], b[..2658]);
    let i = a[2658..].iter().zip(&b[2658..]).position(|(x, y)| x != y)?;
    let j = i % 309;
    let (field, start) = match j {
        0..=40 => ("tag", 0),
        41..=72 => ("pose", 41),
        73..=96 => ("rate", 73),
        97..=128 => ("wheel", 97),
        129..=144 => ("stamp", 129),
        145 => ("valid", 145),
        146 => ("miss", 146),
        147..=226 => ("reference", 147),
        227..=275 => ("rotor", 227),
        _ => ("drive", 276),
    };
    Some((i / 309, field, j - start))
}

pub fn grid(dir: &str) {
    use std::time::Instant;
    let start = Instant::now();
    let full = std::env::var_os("WHEEL_GRID").is_some();
    axial(false);
    #[cfg(feature = "recording-latency")]
    let mut probe =
        latency::Probe::new(&std::env::var("RECORD_ARM").unwrap_or_else(|_| "current".into()));
    println!(
        "row id seed stops excess suppressed recovering longest bad stale parked exposed false_resume settle decision_deg peak_deg rms_deg execute eligible_cuts detected intact alarms missing missing_cuts drift us input_diff output_diff first_stop max_error min_headroom exceeds_headroom"
    );
    println!(
        "sense id seed test episodes one two uncovered cuts hits cut_missing entries entry_hits clean false other eligible band band_hits latency opportunities"
    );
    for precision in [Precision::Like, Precision::Precise] {
        for (name, load) in [("margin", Load(45, 70)), ("stop", Load(60, 80))] {
            for seed in 0..if full { SEEDS } else { 1 } {
                let (base, s) = run(load, seed, 8, Trial::default(), precision);
                let b = s.brake;
                let p = s.peak_tick.max(b + 3);
                assert!(b > 0 && p + 6 < END);
                let approach = if name == "margin" {
                    assert_eq!(s.stops, 0);
                    Some(s.approach.unwrap())
                } else {
                    None
                };
                for (label, trial) in cells(b, p, approach) {
                    let id = format!("{precision:?}-{name}-{label}");
                    #[cfg(feature = "recording-latency")]
                    let ((r, x), sample) = probe.time(load, seed, trial, precision);
                    #[cfg(feature = "recording-latency")]
                    let us = {
                        sample.report(probe.arm(), &id, seed);
                        sample.wall.as_micros()
                    };
                    #[cfg(not(feature = "recording-latency"))]
                    let ((r, x), us) = {
                        let clock = Instant::now();
                        let (r, x) = run(load, seed, 8, trial, precision);
                        ((r, x), clock.elapsed().as_micros())
                    };
                    let input = input_difference(&base.input, &r.input);
                    let output = difference(&base.output, &r.output);
                    if !matches!(trial.fault, Fault::Wide) {
                        assert!(input.is_none_or(|d| d.0 >= trial.at));
                        assert!(output.is_none_or(|d| d.0 >= trial.at));
                    }
                    if matches!(
                        trial.fault,
                        Fault::Miss(_) | Fault::Delay(_) | Fault::Loss(_)
                    ) {
                        assert_eq!(input.unwrap().0, trial.at);
                        assert_eq!(output.unwrap().0, trial.at);
                    }
                    if trial.kick == 6. && matches!(trial.fault, Fault::Control) {
                        assert!(x.truncated > 0);
                    }
                    x.detection.report(&id, seed);
                    if seed == 0 {
                        let (_, fine) = run(load, seed, 16, trial, precision);
                        println!(
                            "rep {id} B={b} P={p} {input:?} {output:?} first={:?} refined={} settle={}/{}",
                            x.first,
                            x.discrete == fine.discrete && x.detection == fine.detection,
                            x.settle,
                            fine.settle
                        );
                        fs::write(format!("{dir}/{id}.in"), &r.input).unwrap();
                        fs::write(format!("{dir}/{id}.out"), &r.output).unwrap();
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
                    #[cfg(feature = "recording-latency")]
                    probe.recycle(r, x);
                }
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

pub fn approach() {
    let load = Load(45, 70);
    let mut counts = [0; 4];
    for seed in 0..SEEDS {
        let (_, base) = run(load, seed, 8, Trial::default(), Precision::Like);
        assert_eq!(base.stops, 0);
        let at = base.approach.unwrap();
        for (i, m) in [0.5, 1.5, 3., 6.].into_iter().enumerate() {
            let (_, s) = run(
                load,
                seed,
                8,
                Trial {
                    at,
                    kick: m,
                    ..Trial::default()
                },
                Precision::Like,
            );
            assert!(s.first.is_none_or(|(t, _)| t >= at as f64));
            counts[i] += usize::from(s.truncated + s.missed_truncations > 0);
            println!("{seed} {at} {m} {:?}", s.first);
        }
    }
    println!("causal cuts {counts:?}");
    assert_eq!(counts[3], 64);
}

#[test]
fn loss_is_not_a_limit_and_knowledge_is_not_tracking() {
    let mut histories = Vec::new();
    for fault in [Fault::Drive(0.), Fault::Rotor(0.)] {
        let (r, s) = run(
            Load(45, 70),
            0,
            8,
            Trial {
                at: 4,
                kick: 0.,
                fault,
            },
            Precision::Precise,
        );
        assert_eq!((s.stops, s.truncated, s.missed_truncations), (0, 0, 0));
        assert!(!s.execute && s.decision > 70.);
        let tape = Tape::decode(&r.input, Case::Nominal).unwrap();
        // Independent angle from the recorded estimate and the identity reference.
        let angle = 2.
            * tape.ticks[360].estimate.attitude.0[0]
                .abs()
                .acos()
                .to_degrees();
        assert!((angle - s.decision).abs() < 50e-6);
        let mut history = Vec::new();
        tape.walk(|k, o| {
            if k == 5 {
                assert_eq!(
                    o.indications.alarm,
                    [1, 1, 0, u8::from(matches!(fault, Fault::Drive(_))), 0]
                );
            }
            assert_eq!(o.indications.alarm[4], 0);
            history.push(o.command.limited.map(f64::to_bits));
        })
        .unwrap();
        histories.push(history);
    }
    assert_eq!(histories[0], histories[1]);
}
