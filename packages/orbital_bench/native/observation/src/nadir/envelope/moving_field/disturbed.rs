//! Offline anisotropic field study. Only measured packets and the declared
//! vehicle ceiling cross into the replay walk.
use super::*;
use orbital_foundation_rotation::Quaternion;
use orbital_foundation_rotation::Vector3;
mod check;
mod environment;
use check::{Hold, Interval, momentum};
use environment::{J, Load, Sky, Vehicle};
use std::time::Instant;

#[derive(Clone, Copy, Debug, Default)]
enum Fault {
    #[default]
    None,
    Drive(usize, usize, i8),
    Impulse(usize, f64),
    Seize,
    Loss(usize),
}
impl Fault {
    fn torque(self, k: usize, mut u: [f64; 4]) -> [f64; 4] {
        match self {
            Self::Drive(start, i, sign) if k >= start => {
                u[i] = if sign == 0 { -u[i] } else { 0.02 * sign as f64 }
            }
            Self::Loss(i) if k >= 360 => match i {
                0..=3 => u[i] = 0.,
                4 => u = [0.; 4],
                _ => u = u.map(|x| x * 0.5),
            },
            _ => {}
        }
        u
    }
    fn jump(self, k: usize, p: &mut Plant, expected: &mut V) -> f64 {
        match self {
            Self::Impulse(start, x) if k == start => {
                p.rate.0[0] += x / J[0];
                *expected = add(*expected, rotate(p.q.0, [x, 0., 0.]));
                x / J[0]
            }
            Self::Seize if k == 365 => {
                let w = p.h[1] / J[1];
                p.rate.0[1] += w;
                p.h[1] = 0.;
                w.abs()
            }
            _ => 0.,
        }
    }
}

#[derive(Clone, Copy)]
struct Trial {
    load: Load,
    bias: f64,
    radial: bool,
    fault: Fault,
}
#[derive(Default, Debug)]
struct Stats {
    execute: usize,
    alarm: usize,
    first: Option<usize>,
    last: usize,
    guaranteed: usize,
    unsafe_runs: usize,
    observed: usize,
    witnessed: usize,
    outside: usize,
    unresolved: usize,
    stops: usize,
    clips: usize,
    peak: f64,
    ape: f64,
    torque: f64,
    wheel: f64,
    load: f64,
    balance: f64,
}
struct Study<'a> {
    data: &'a ScenarioData<'a>,
    truth: &'a [Truth],
    sky: &'a [Sky],
}
#[derive(Default)]
struct Trace {
    input: Vec<u8>,
    output: Vec<u8>,
    states: Vec<Plant>,
}

impl Study<'_> {
    fn history(
        &self,
        trial: Trial,
        seed: u64,
        stats: &mut Stats,
        steps: usize,
        mut trace: Option<&mut Trace>,
    ) {
        let Trial {
            load,
            bias,
            radial,
            fault,
        } = trial;
        let data = self.data;
        let c = if trace.is_some() && data.index == 1 && !radial {
            CORRELATED
        } else {
            WHITE
        };
        let fixes = data.draws(c, seed, 7);
        let first = fixes[0].unwrap();
        let mut sim = FieldWalk::<Host>::configured(
            data.epoch,
            first,
            Model::new(c, "G").gm.unwrap(),
            &data.field,
            Case::Late,
            Some(load.cap),
        )
        .unwrap();
        if let Some(r) = trace.as_deref_mut() {
            r.input.extend(DISTURBED);
            r.input.extend(load.cap.to_le_bytes());
            r.input.extend(&data.header(c, 0, &fixes)[FIELD.len()..]);
        }
        let q = sim.plan().initial_pose();
        let mut p = Plant {
            q: Quaternion(q),
            rate: Vector3::ZERO,
            h: check::prior_bias(first, q, bias, radial),
        };
        let mut expected = momentum(p);
        let mut rng = Random(seed + 10000);
        let mut errors = Random(seed + 20000);
        let mut old: Option<([f64; 4], [f64; 4], [f64; 4])> = None;
        let mut latched = false;
        let mut guaranteed = false;
        let mut execute = false;
        let mut terms = None;
        let mut safe = true;
        let mut observed = false;
        let mut witnessed = false;
        let mut contained = true;
        let dt = 1. / steps as f64;
        for k in 0..=END {
            let mut t = stand_in(k, &p, &mut rng);
            let measured = p.h.map(|v| v + errors.draw() * monitor::DELTA);
            t.feedback.as_mut().unwrap().value = measured;
            assert!(
                angle(p.q.0, t.estimate.attitude.0) * MICRO <= 50.
                    && difference(p.rate.0, t.estimate.body_rate.0) * MICRO <= 10.
            );
            let mut mask = 0;
            if let Some((prior, actual, published)) = old {
                for i in 0..4 {
                    if (measured[i] - prior[i] - published[i]).abs() > 0.0002 + 1e-15 {
                        mask |= 1 << i
                    }
                    if k <= 360 && (p.h[i] - actual[i] - published[i]).abs() > 0.0004 + 2e-15 {
                        guaranteed = true
                    }
                }
            }
            if mask != 0 && !latched {
                latched = true;
                stats.alarm += 1;
                stats.first = Some(stats.first.unwrap_or(k).min(k));
                stats.last = stats.last.max(k);
            }
            let mut frame = assessment(k);
            let fix = if k > 0 && k % 60 == 0 {
                fixes[k / 60].as_ref()
            } else {
                None
            };
            let s = sim.step(&t, fix, frame.as_mut()).unwrap();
            if let Some(r) = trace.as_deref_mut() {
                let start = r.input.len();
                store(&mut r.input, &t);
                assert_eq!(r.input.len() - start, 309);
                moving_row(&mut r.output, &s);
                r.states.push(p);
            }
            let out = s.output;
            let u = out.command.limited;
            old = Some((measured, p.h, u));
            assert_eq!(out.indications.alarm[0], mask);
            assert_eq!(out.indications.covered[0], if k == 0 { 0 } else { 15 });
            if latched {
                assert_eq!(s.reference.unwrap_err(), Refusal::Actuator);
                assert!(s.evidence.is_none() && out.mode == Mode::Suppressed && u == [0.; 4]);
            } else if k >= 180 {
                let r = s.reference.unwrap();
                assert!(errors_for(r, &self.truth[k]));
            }
            for (i, clip) in out.command.clips.iter().enumerate() {
                assert!(u[i].abs() <= 0.02);
                if out.mode == Mode::Active {
                    assert!((measured[i] + u[i]).abs() <= 0.2 + 1e-14);
                }
                stats.clips += usize::from(clip.rating || clip.envelope || clip.momentum);
            }
            if let Some((_, d)) = out.assessment {
                let admitted = d.outcome == Outcome::Execute;
                if let Ok(r) = s.reference {
                    check::admission(&t, r, load, s.evidence);
                }
                if let Some([e, w, a]) = s.evidence {
                    let margin = 45000 - i128::from(e + 50 + 10 * w + 50 * a);
                    assert_eq!(d.margins[..4], [19000, 19000000, 50, margin]);
                    assert_eq!(admitted, k == 360 && margin > 0);
                    if admitted {
                        assert!(
                            d.unknown == 0
                                && sim
                                    .navigator()
                                    .tag()
                                    .covers(Gps(data.epoch + 370 * SECOND as i64))
                        );
                        terms = Some([(e + 50) as f64, w as f64, a as f64]);
                    }
                } else {
                    assert!(d.unknown & 4 != 0 && !admitted)
                }
                if k == 360 {
                    execute = admitted;
                    assert!(!guaranteed || !execute)
                } else {
                    assert!(!admitted)
                }
            }
            let (mut ape, mut rate) = if execute {
                check::absolute(p, &self.truth[k])
            } else {
                (0., 0.)
            };
            observed |= ape >= 50000.;
            let n = sim.navigator();
            let mut flow = Flow {
                cache: *n.perturbation(),
                elapsed: (k % 60) as f64,
            };
            let mut pv = if execute {
                let sample = n.kinematics(data.epoch + t.now as i64).unwrap();
                [sample.r, sample.v]
            } else {
                [[0.; 3]; 2]
            };
            let actual = fault.torque(k, u);
            let mut hold = Hold {
                sky: &self.sky[k..],
                load,
                u: actual,
                dt,
            };
            for j in 0..if k == END { 1 } else { steps } {
                let offset = j as f64 * dt;
                if j == steps / 2 {
                    rate += fault.jump(k, &mut p, &mut expected) * MICRO;
                    if matches!(fault, Fault::Seize) && k == 365 {
                        hold.u[1] = 0.
                    }
                }
                if k == END {
                    hold.dt = 0.
                }
                if let Some(bounds) = terms {
                    let interval = Interval {
                        hold,
                        p,
                        flow,
                        pv,
                        t: (k - 360) as f64 + offset,
                        terms: bounds,
                    };
                    contained &= interval.check(stats, 12, &mut witnessed);
                    let acc = hold.acceleration(p);
                    let (cone, radius) = sim.plan().cone();
                    let clear = difference(rotate(p.q.0, [0., 0., 1.]), cone) - radius;
                    safe &= clear > hold.dt * (norm(p.rate.0) + hold.dt * acc / 2.) + 1. / MICRO;
                    let growth = acc * MICRO + 10.;
                    ape += hold.dt * (rate + hold.dt * growth / 2.);
                    rate += hold.dt * growth;
                    stats.ape = stats.ape.max(ape);
                    safe &= ape < 50000.;
                    pv = flow.step(pv, hold.dt);
                    flow.elapsed += hold.dt;
                }
                if k < END {
                    hold.advance(&mut p, offset, &mut expected, stats)
                }
            }
        }
        stats.observed += usize::from(observed);
        stats.witnessed += usize::from(witnessed);
        stats.guaranteed += usize::from(guaranteed);
        stats.execute += usize::from(execute);
        stats.outside += usize::from(execute && !contained);
        stats.unsafe_runs += usize::from(execute && !safe);
    }
}
fn errors_for(r: Reference, t: &Truth) -> bool {
    errors(r, t).into_iter().zip(LIMITS).all(|(x, y)| x <= y)
}

impl Study<'_> {
    fn block(&self, name: &str, trial: Trial) -> Stats {
        let n = if matches!(trial.fault, Fault::None) {
            256
        } else {
            64
        };
        let start = Instant::now();
        let mut stats = Stats::default();
        for seed in 8000000..8000000 + n {
            self.history(trial, seed, &mut stats, 8, None);
        }
        let lower = convergence::wilson(stats.execute, n as usize)[0];
        println!(
            "{} {name} {} {:?} {lower:.6} {stats:?}",
            self.data.index, trial.bias, trial.fault
        );
        eprintln!(
            "{} {name} ns/history {}",
            self.data.index,
            start.elapsed().as_nanos() / n as u128
        );
        if matches!(trial.fault, Fault::None | Fault::Loss(_)) {
            assert_eq!(
                (stats.unsafe_runs, stats.outside, stats.unresolved),
                (0, 0, 0)
            );
        }
        stats
    }

    fn record(&self, path: &Path, id: usize, trial: Trial) {
        let mut base = Trace::default();
        let mut fine = Trace::default();
        let mut stats = Stats::default();
        let mut refined = Stats::default();
        self.history(trial, 8000000, &mut stats, 8, Some(&mut base));
        self.history(trial, 8000000, &mut refined, 16, Some(&mut fine));
        assert_eq!(
            (stats.execute, stats.first),
            (refined.execute, refined.first)
        );
        for (a, b) in base.states.iter().zip(fine.states) {
            assert!(angle(a.q.0, b.q.0) < 1e-7 && difference(a.rate.0, b.rate.0) < 1e-8);
            assert!(a.h.iter().zip(b.h).all(|(x, y)| (x - y).abs() < 1e-8));
        }
        assert!(moving_replay(&base.input).unwrap() == base.output);
        println!("record {id} {stats:?}");
        fs::write(path.join(format!("nadir-{id}.in")), base.input).unwrap();
        fs::write(path.join(format!("nadir-{id}.out")), base.output).unwrap();
    }

    fn grid(&self, path: &Path) {
        let i = self.data.index;
        let mut p0 = Block::default();
        for seed in 8000000..8000256 {
            closed(self.data, WHITE, seed, 0, self.truth, &mut p0, false);
        }
        assert!(p0.hard() && p0.score.execute == 256);
        let moderate = Trial {
            load: Load::new(i, false, 1),
            bias: 0.,
            radial: false,
            fault: Fault::None,
        };
        let upper = Trial {
            load: Load::new(i, true, 1),
            ..moderate
        };
        self.block(
            "P1",
            Trial {
                load: Load::new(i, false, 0),
                ..moderate
            },
        );
        // Post-registration diagnostic. Excluded from the registered verdict.
        for bias in [0.02, 0.08] {
            self.block("normal", Trial { bias, ..moderate });
        }
        let control = self.block("P2", moderate);
        self.block("P3", upper);
        let mut high = Trial {
            bias: 0.08,
            ..upper
        };
        self.block(
            "P4",
            Trial {
                bias: 0.02,
                ..upper
            },
        );
        let p4 = self.block("P4", high);
        let mut largest =
            (convergence::wilson(control.execute, 256)[0] >= 0.95).then_some(moderate);
        for bias in [0.001, 0.005, 0.01, 0.02, 0.04, 0.08] {
            let trial = Trial {
                bias,
                radial: true,
                ..moderate
            };
            let stats = self.block("P5", trial);
            if convergence::wilson(stats.execute, 256)[0] >= 0.95 {
                largest = Some(trial)
            }
        }
        for m in [3, 10, 30] {
            self.block(
                &format!("P6x{m}"),
                Trial {
                    load: Load::new(i, false, m),
                    ..moderate
                },
            );
        }
        let coverage = |trial| {
            for j in 0..6 {
                self.block(
                    "loss",
                    Trial {
                        fault: Fault::Loss(j),
                        ..trial
                    },
                );
            }
        };
        coverage(high);
        if p4.execute == 0 {
            high.load = moderate.load;
            coverage(high);
        }
        if let Some(trial) = largest {
            coverage(trial)
        }
        let biased = Trial {
            bias: 0.02,
            ..moderate
        };
        let challenge = |fault| {
            self.block("fault", Trial { fault, ..biased });
        };
        for start in [330, 359, 362] {
            for axis in 0..3 {
                for sign in [-1, 0, 1] {
                    challenge(Fault::Drive(start, axis, sign))
                }
            }
        }
        for start in [355, 365] {
            for x in [1e-5, 1e-4, 1e-3] {
                challenge(Fault::Impulse(start, x))
            }
        }
        challenge(Fault::Seize);
        assert_eq!(largest.unwrap().bias, TRANSVERSE[i]);
        self.records(path)
    }

    fn records(&self, path: &Path) {
        let i = self.data.index;
        let moderate = Trial {
            load: Load::new(i, false, 1),
            bias: 0.,
            radial: false,
            fault: Fault::None,
        };
        let biased = Trial {
            bias: 0.02,
            ..moderate
        };
        let upper = Trial {
            load: Load::new(i, true, 1),
            ..moderate
        };
        if i == 1 {
            self.record(path, 30, biased);
            self.record(
                path,
                31,
                Trial {
                    bias: 0.08,
                    ..upper
                },
            );
            self.record(
                path,
                32,
                Trial {
                    fault: Fault::Drive(359, 0, 1),
                    ..biased
                },
            );
        }
        if i == 0 {
            self.record(
                path,
                33,
                Trial {
                    load: Load::new(i, false, 30),
                    ..moderate
                },
            );
        }
        self.record(
            path,
            34 + i,
            Trial {
                bias: TRANSVERSE[i],
                radial: true,
                ..moderate
            },
        );
    }
}
// Measured largest passing levels. The full sweep checks these before recording.
const TRANSVERSE: [f64; 4] = [0.005, 0.005, 0.01, 0.005];
pub(crate) fn run() {
    let dir = std::env::args().nth(2).unwrap();
    let path = std::env::args().nth(3).unwrap();
    let records = std::env::args().nth(4).is_some_and(|s| s == "records");
    let dir = Path::new(&dir);
    for i in 0..4 {
        let mut terms = [Term::default(); TERMS];
        let data = ScenarioData::new(i, &mut terms, false);
        let truth = grid::check_arc(dir, i);
        let sky = environment::sky(dir, i, &truth);
        let study = Study {
            data: &data,
            truth: &truth,
            sky: &sky,
        };
        if records {
            study.records(Path::new(&path))
        } else {
            study.grid(Path::new(&path))
        }
        if i == 0 {
            plant_cost(&sky)
        }
    }
}

fn plant_cost(sky: &[Sky]) {
    use std::hint::black_box;
    let mut times = [[0; 7]; 2];
    for round in 0..8 {
        for index in [round % 2, 1 - round % 2] {
            let load = Load::new(0, false, index as u16);
            let start = Instant::now();
            for _ in 0..100 {
                let mut p = Plant {
                    q: Quaternion([1., 0., 0., 0.]),
                    rate: Vector3::ZERO,
                    h: [0.; 4],
                };
                for k in 0..END {
                    let u = black_box([1e-6, -2e-6, 0., 0.]);
                    if index == 0 {
                        p.advance(&Vehicle, u, 1., 8, f64::sqrt, |_, _, _| {})
                    } else {
                        p.loaded(
                            &Vehicle,
                            u,
                            1.,
                            8,
                            f64::sqrt,
                            |_, _, _| {},
                            |t, q, _| Vector3(load.torque(&sky[k..], t, q.0)),
                        )
                    }
                    black_box(&p);
                }
            }
            if round > 0 {
                times[index][round - 1] = start.elapsed().as_nanos() / (100 * END as u128)
            }
        }
    }
    for mut samples in times {
        samples.sort_unstable();
        eprintln!("plant ns/s {samples:?}")
    }
}

#[test]
fn profile_and_current_alarm_survive_playback() {
    // Reuse the small prior pack without requiring the offline force files.
    let mut terms = [Term::default(); TERMS];
    let data = ScenarioData::new(0, &mut terms, false);
    let (original, _) = closed(&data, WHITE, 0, 0, &[], &mut Block::default(), true);
    let mut bytes = DISTURBED.to_vec();
    bytes.extend(12u16.to_le_bytes());
    bytes.extend(&original[FIELD.len()..]);
    let mut storage = [Term::default(); TERMS];
    let tape = FieldTape::decode(&bytes, &mut storage).unwrap();
    // Isolate an alarm on the assessment packet itself. Account
    // for all prior published commands in the supplied measurements.
    let mut walk = tape.start().unwrap();
    let mut wheels = [0.; 4];
    for (k, t) in tape.tape.ticks.iter().enumerate() {
        let mut t = *t;
        if k == 360 {
            wheels[0] += 0.001;
        }
        t.feedback.as_mut().unwrap().value = wheels;
        let row = walk
            .step(&t, tape.measurement(k), assessment(k).as_mut())
            .unwrap();
        wheels = from_fn(|i| wheels[i] + row.output.command.limited[i]);
        if k < 360 {
            assert!(row.reference.is_ok());
            continue;
        }
        assert_eq!(row.reference.unwrap_err(), Refusal::Actuator);
        assert_eq!(row.output.command.limited, [0.; 4]);
        assert!(row.evidence.is_none());
        if k == 360 {
            assert_eq!(row.output.indications.alarm[0], 1);
            assert_ne!(row.output.assessment.unwrap().1.outcome, Outcome::Execute);
        }
    }
    bytes[DISTURBED.len()..][..2].copy_from_slice(&361u16.to_le_bytes());
    assert!(moving_replay(&bytes).is_err());
}
