//! Offline synthesis. The flight-style walk never sees the Taylor arc or plant.
use super::*;
use orbital_foundation_rotation::{Quaternion, Reference, Vector3};
type V = [f64; 3];
use moving::{Case, Refusal, Walk};
#[path = "axes_oracle.rs"]
mod geometry;
#[allow(dead_code)]
#[path = "../tests/guidance/oracle.rs"]
mod oracle;
use geometry::{Truth, add, axes, rotation, scale};
use oracle::{angle, difference, norm, rotate};

const MICRO: f64 = 180e6 / std::f64::consts::PI;
const PLAN: &[u8] = include_bytes!("../fixtures/nadir_plan.bin");
fn truth(k: usize) -> [V; 4] {
    let mut row = include_bytes!("../fixtures/nadir_truth.bin")[96 * k..]
        .as_chunks::<8>()
        .0
        .iter();
    from_fn(|_| from_fn(|_| f64::from_le_bytes(*row.next().unwrap())))
}

fn receiver<const N: usize>(seed: u64) -> (nav::Prior, [nav::Fix; N]) {
    let gps = i64::from_le_bytes(PLAN[..8].try_into().unwrap());
    let mut rng = Random(seed);
    let mut sample = |k| {
        let pv = truth(k);
        from_fn(|j| pv[j / 3][j % 3] + rng.normal() * SIGMA[j])
    };
    let mut factor = [0.; 21];
    let mut covariance = [[0.; 6]; 6];
    for (i, s) in SIGMA.iter().enumerate() {
        factor[i * (i + 3) / 2] = *s;
        covariance[i][i] = s * s;
    }
    let prior = nav::Prior {
        tag: gps,
        last_accepted: gps,
        state: sample(0),
        factor,
    };
    (
        prior,
        from_fn(|i| nav::Fix {
            tag: gps + (i as i64 + 1) * nav::MINUTE,
            value: sample((i + 1) * 60),
            covariance,
        }),
    )
}

fn inputs(seed: u64, case: Case) -> (Vec<u8>, nav::Prior, [nav::Fix; 6]) {
    let gps = i64::from_le_bytes(PLAN[..8].try_into().unwrap());
    let mut b = Vec::with_capacity(120000);
    b.extend(MOVING);
    b.push(case as u8);
    b.extend(HEADER);
    b.extend(SECOND.to_le_bytes());
    b.extend(gps.to_le_bytes());
    let (prior, mut fixes) = receiver::<6>(seed);
    if case == Case::RejectedSecond {
        fixes[1].value[0] += 1.;
    }
    b.extend(prior.tag.to_le_bytes());
    b.extend(prior.last_accepted.to_le_bytes());
    doubles(&mut b, prior.state.into_iter().chain(prior.factor));
    for fix in &fixes {
        b.extend(fix.tag.to_le_bytes());
        doubles(&mut b, fix.value);
    }
    b.extend(&PLAN[8..]);
    b.push(Precision::Like as u8);
    (b, prior, fixes)
}

#[derive(Debug, Default)]
struct Score {
    rows: [usize; 2],
    refused: usize,
    gated_fixes: usize,
    errors: V,
    supplied_accel: f64,
    true_accel: f64,
    gyro: f64,
    reset: [f64; 2],
    peak: [f64; 2],
    jump: f64,
    settled: usize,
    torque: f64,
    momentum: f64,
    clips: usize,
    stops: usize,
    tracking: f64,
    ape: f64,
    rate: f64,
    knowledge: f64,
    minimum_chord_margin: Option<f64>,
    supplied: V,
    left: V,
    misses: [usize; 3],
    unresolved: usize,
    eligible: usize,
    execute: usize,
    first: Option<(u64, usize)>,
    checks: usize,
}
impl Score {
    fn reference(
        &mut self,
        seed: u64,
        k: usize,
        age: i64,
        side: usize,
        row: Reference,
        ideal: &Truth,
    ) {
        self.rows[side] += 1;
        let errors = errors(row, ideal);
        for (i, x) in errors.into_iter().enumerate() {
            assert!(x.is_finite());
            self.errors[i] = self.errors[i].max(x);
            let group = if side == 0 {
                &mut self.supplied
            } else {
                &mut self.left
            };
            group[i] = group[i].max(x);
            if x > LIMITS[i] {
                println!(
                    "exceed seed={seed} k={k} age={age} side={side} component={i} value={}",
                    x
                );
                self.misses[i] += 1;
                self.first.get_or_insert((seed, k));
            }
        }
    }
}

const LIMITS: V = [5000., 1., 0.1];
fn errors(row: Reference, ideal: &Truth) -> V {
    [
        norm(rotation(axes(row.attitude), ideal.rtn)),
        difference(row.rate_inertial_rad_s.vector().0, ideal.rate),
        difference(row.acceleration_inertial_rad_s2.vector().0, ideal.accel),
    ]
    .map(|x| x * MICRO)
}

mod convergence;
pub(super) mod envelope;
mod score;
use score::Window;

fn stand_in(k: usize, p: &Plant, rng: &mut Random) -> Tick {
    let estimate = control::Estimate {
        attitude: Quaternion(product(p.q.0, small((rng.draw() * 30. + 10.) / MICRO))),
        body_rate: Vector3(p.rate.0.map(|v| v + rng.draw() * 1e-7)),
    };
    let [x, y, z, u] = p.h;
    tick(k, estimate, [x, y, z + 1e-7, u - 1e-7])
}
fn assessment(k: usize) -> Option<shadow::Frame> {
    match k {
        300 => Some(PLAN[8..8 + shadow::SIZE].try_into().unwrap()),
        360 => Some(PLAN[8 + shadow::SIZE..].try_into().unwrap()),
        _ => None,
    }
}
impl Score {
    fn physical(
        &mut self,
        p: &Plant,
        estimate: control::Estimate,
        cmd: Command,
        (cone, radius): (V, f64),
    ) -> f64 {
        let [x, y, z, u] = p.h;
        let wheels = cmd.limited;
        let a = norm([wheels[0], wheels[1], wheels[2] + wheels[3]]) / 5.;
        let ake = angle(p.q.0, estimate.attitude.0) * MICRO;
        assert!(ake <= 50. && difference(p.rate.0, estimate.body_rate.0) * MICRO <= 10.);
        self.knowledge = self.knowledge.max(ake);
        let h = norm(add(scale(p.rate.0, 5.), [x, y, z + u]));
        assert!(h <= 1e-6);
        self.gyro = self.gyro.max(norm(p.rate.0) * h * MICRO / 5.);
        for (i, v) in wheels.iter().enumerate() {
            self.torque = self.torque.max(v.abs());
            self.momentum = self.momentum.max(p.h[i].abs());
            let c = cmd.clips[i];
            self.clips += usize::from(c.rating || c.envelope || c.momentum);
            self.stops += usize::from(p.h[i].abs() >= 0.2);
        }
        difference(rotate(p.q.0, [0., 0., 1.]), cone) - radius - norm(p.rate.0) - a / 2.
    }
}

fn run(seed: u64, case: Case, score: &mut Score, dir: Option<&str>) {
    let (mut input, prior, fixes) = inputs(seed, case);
    let mut output = Vec::with_capacity(90000);
    let mut sim = Walk::<Host>::new(&prior, case).unwrap();
    let mut p = Plant {
        q: Quaternion(sim.plan().initial_pose()),
        rate: Vector3::ZERO,
        h: [0.; 4],
    };
    let mut rng = Random(seed + 10000);
    let mut window = None;
    let mut refused = None;
    let mut accepted_before = 0;
    let nominal = matches!(case, Case::Nominal | Case::Late | Case::MissingAtJoin);
    let acquire = case.acquisition();
    let mut settled = acquire;
    let mut eligible = true;
    let mut execute = false;
    let mut minimum = f64::INFINITY;
    let mut previous = None;
    for k in 0..=END {
        let now = k as u64 * SECOND;
        let t = stand_in(k, &p, &mut rng);
        let before = input.len();
        store(&mut input, &t);
        assert!(input.len() - before <= 512);
        let join = k > 0 && k.is_multiple_of(60);
        let fix = (join && case.receives(k)).then(|| &fixes[k / 60 - 1]);
        let mut frame = assessment(k);
        let last = sim.navigator().estimate().unwrap().orbit.last_accepted;
        let left = if k >= acquire && join && nominal && refused.is_none() {
            Some(sim.plan().reference(sim.navigator(), now).unwrap())
        } else {
            None
        };
        let s = sim.step(&t, fix, frame.as_mut()).unwrap();
        moving_row(&mut output, &s);
        if join {
            let status = s.output.navigation.unwrap().0.status;
            if k < acquire && status == nav::Status::Accepted {
                accepted_before += 1;
            }
            if status == nav::Status::InnovationGate {
                score.gated_fixes += 1;
                if nominal {
                    println!("innovation gate {case:?} seed={seed} k={k}");
                }
            }
            match (case, k) {
                (Case::RejectedSecond, 120) => assert_eq!(status, nav::Status::InnovationGate),
                (Case::LateOutage, 360) => assert_eq!(status, nav::Status::Expired),
                (Case::MissingAtJoin, 180) => {
                    assert_eq!(status, nav::Status::Missing);
                    let actual = s.reference.unwrap();
                    let expected = left.unwrap();
                    assert_eq!(
                        actual.attitude.0.map(f64::to_bits),
                        expected.attitude.0.map(f64::to_bits)
                    );
                    assert_eq!(
                        actual.rate_inertial_rad_s.vector().0.map(f64::to_bits),
                        expected.rate_inertial_rad_s.vector().0.map(f64::to_bits)
                    );
                    assert_eq!(
                        actual
                            .acceleration_inertial_rad_s2
                            .vector()
                            .0
                            .map(f64::to_bits),
                        expected
                            .acceleration_inertial_rad_s2
                            .vector()
                            .0
                            .map(f64::to_bits)
                    );
                }
                _ => (),
            }
        }
        let active = nominal && s.reference.is_ok();
        if active {
            assert_eq!(
                s.output.mode,
                if k == END {
                    Mode::Terminal
                } else {
                    Mode::Active
                }
            );
        }
        let wheels = s.output.command.limited;
        let (cone, radius) = sim.plan().cone();
        let clear = score.physical(&p, t.estimate, s.output.command, (cone, radius));
        minimum = minimum.min(clear);
        if k >= 360 {
            eligible &= clear > 0.
        }
        if let Some((_, d)) = s.output.assessment {
            if k == 300 {
                assert_ne!(d.outcome, shadow::Outcome::Execute);
                if nominal {
                    assert_eq!(d.outcome, shadow::Outcome::Defer);
                }
            }
            if refused.is_some() {
                assert_ne!(d.unknown & 4, 0);
                assert!(s.evidence.is_none());
            }
            if k == 360 {
                execute = d.outcome == shadow::Outcome::Execute;
                if !active {
                    assert_ne!(d.unknown & 4, 0);
                    assert!(!execute)
                }
            }
            if active {
                // The same two resource traces apply to every seed. The
                // independent ground replay checks their complete inputs.
                assert_eq!(d.unknown, 0);
                assert_eq!(d.margins[..3], [19000, 19_000_000, 50]);
                let [e, v, g] = s.evidence.expect("nominal evidence");
                window = Some(Window {
                    start: k,
                    terms: [(e + 50) as f64, v as f64, g as f64],
                });
                assert_eq!(d.margins[3], 45000 - i128::from(e + 50 + 10 * v + 50 * g));
            }
        }
        match s.reference {
            Err(reason) => {
                assert_eq!(wheels, [0.; 4]);
                assert_eq!(s.output.mode, Mode::Suppressed);
                assert_eq!(refused.get_or_insert((k, reason)).1, reason);
            }
            Ok(r) => {
                if k >= acquire - 60 {
                    let err = angle(p.q.0, r.attitude.0) * MICRO;
                    let i = usize::from(k >= acquire);
                    score.peak[i] = score.peak[i].max(err);
                    if k >= acquire && err >= 45000. {
                        settled = k + 1
                    }
                }
                if k >= acquire && nominal {
                    let ideal = Truth::new(truth(k));
                    score.supplied_accel = score
                        .supplied_accel
                        .max(norm(r.acceleration_inertial_rad_s2.vector().0) * MICRO);
                    score.true_accel = score.true_accel.max(norm(ideal.accel) * MICRO);
                    assert!(score.supplied_accel.max(score.true_accel) < 10. && score.gyro < 1.);
                    for (side, row) in [Some(r), left].into_iter().enumerate() {
                        let Some(row) = row else { continue };
                        let accepted = if side == 1 {
                            last
                        } else {
                            sim.navigator().estimate().unwrap().orbit.last_accepted
                        };
                        let age = (prior.tag + now as i64 - accepted) / SECOND as i64;
                        score.reference(seed, k, age, side, row, &ideal);
                    }
                    if let Some(l) = left {
                        score.jump = score.jump.max(angle(l.attitude.0, r.attitude.0) * MICRO)
                    }
                    let gps = prior.tag + now as i64;
                    let q = sim.navigator().kinematics(gps).unwrap();
                    if let Some(start) = previous {
                        score.reset(start, left.unwrap_or(r));
                    }
                    previous = Some([q.r, q.v]);
                    if let Some(w) = window.filter(|w| k <= w.start + 10) {
                        let ok = w.check(score, k, p, wheels, [q.r, q.v], &ideal);
                        score.unresolved += usize::from(!ok);
                        if k >= 360 {
                            eligible &= ok
                        }
                    }
                }
            }
        }
        if case == Case::Cone && k == 360 {
            assert!(s.reference.is_ok() && s.evidence.is_none());
            let separation = |ns: u64| {
                let q = sim.navigator().kinematics(prior.tag + ns as i64).unwrap();
                difference(scale(q.r, -1. / norm(q.r)), cone)
            };
            for j in 360..=370 {
                assert!(separation(j * SECOND) > radius);
            }
            assert!(separation(365 * SECOND + SECOND / 2) < radius - 1e-10);
        }
        if case == Case::Correction && k == 360 {
            assert_eq!(s.output.navigation.unwrap().0.status, nav::Status::Accepted);
        }
        if case == Case::Outage && k == 300 {
            assert!(s.reference.is_ok() && s.evidence.is_none());
            assert_eq!(
                sim.plan().reference(sim.navigator(), now + 1).err(),
                Some(Refusal::Expired)
            );
        }
        if k < END {
            p.advance(&Array, wheels, 1., 8, f64::sqrt, |_, _, _| {});
        }
    }
    assert_eq!(
        refused,
        match case {
            Case::Nominal | Case::MissingAtJoin => None,
            Case::Late => (accepted_before < 2).then_some((acquire, Refusal::Unconverged)),
            Case::EarlyGate | Case::MissingFirst | Case::RejectedSecond | Case::LateOutage =>
                Some((acquire, Refusal::Unconverged)),
            Case::Acquisition => Some((120, Refusal::Clearance)),
            Case::Correction => Some((360, Refusal::Clearance)),
            Case::Pose | Case::Rate => Some((120, Refusal::Join)),
            Case::Cone => Some((365, Refusal::Clearance)),
            Case::Outage => Some((301, Refusal::Expired)),
        }
    );
    if nominal {
        score.minimum_chord_margin = Some(
            score
                .minimum_chord_margin
                .unwrap_or(f64::INFINITY)
                .min(minimum),
        );
        assert!(minimum > 0.);
        if refused.is_some() {
            score.refused += 1;
            println!("refused seed={seed} {refused:?}");
        } else {
            score.settled = score.settled.max(settled);
        }
        score.eligible += eligible as usize;
        score.execute += execute as usize;
        assert!(!execute || eligible, "permissive seed {seed}");
    }
    let actual = moving_replay(&input).unwrap();
    if actual != output {
        panic!(
            "replay {seed} {case:?} at {:?}",
            actual.iter().zip(&output).position(|(a, b)| a != b)
        )
    }
    if let Some(dir) = dir {
        fs::write(format!("{dir}/nadir-{}.in", case as u8), input).unwrap();
        fs::write(format!("{dir}/nadir-{}.out", case as u8), output).unwrap();
    }
}

pub fn grid(dir: Option<&str>) {
    if dir.is_none() {
        convergence::study();
    }
    representatives(dir);
    envelope::moving_field::representatives(dir, &[]);
}

fn representatives(dir: Option<&str>) {
    for case in moving::CASES {
        let mut score = Score::default();
        run(0, case, &mut score, dir);
        if matches!(case, Case::MissingAtJoin | Case::Late) {
            assert_eq!((score.execute, score.unresolved, score.first), (1, 0, None));
        }
    }
}

#[test]
fn regenerated_moving_cases() {
    representatives(None);
}

#[test]
fn early_rate_misses_are_left_limits() {
    let mut score = Score::default();
    for seed in [48, 144] {
        run(seed, Case::Nominal, &mut score, None);
        assert!(score.supplied[1] < 1.);
    }
    assert_eq!(score.first, Some((48, 120)));
    assert_eq!(score.misses, [0, 2, 0]);
    assert_eq!((score.execute, score.unresolved), (2, 0));
}

#[test]
fn moving_input_faults() {
    let (_, prior, fixes) = inputs(0, Case::Nominal);
    for change in [
        |t: &mut Tick| t.attitude.sample = Scenario(t.now - 1),
        |t: &mut Tick| t.attitude.quality = Quality::Invalid,
        |t: &mut Tick| t.estimate.body_rate.0[1] = f64::NAN,
        |t: &mut Tick| t.estimate.attitude.0[3] = f64::INFINITY,
    ] {
        let mut walk = Walk::<Host>::new(&prior, Case::Nominal).unwrap();
        for k in 0..=360 {
            let mut t = tick(
                k,
                control::Estimate {
                    attitude: Quaternion([1., 0., 0., 0.]),
                    body_rate: Vector3::ZERO,
                },
                [0.; 4],
            );
            let fix = (k > 0 && k % 60 == 0).then(|| &fixes[k / 60 - 1]);
            if k == 360 {
                let r = walk
                    .plan()
                    .reference(walk.navigator(), 360 * SECOND)
                    .unwrap();
                t.estimate.attitude = r.attitude;
                t.estimate.body_rate = Vector3(rotate(
                    oracle::inverse(r.attitude.0),
                    r.rate_inertial_rad_s.vector().0,
                ));
                let [a, b, c] = scale(t.estimate.body_rate.0, -5.);
                t.feedback.as_mut().unwrap().value = [a, b, c / 2., c / 2.];
                change(&mut t);
                let mut frame: shadow::Frame = PLAN[8 + shadow::SIZE..].try_into().unwrap();
                let s = walk.step(&t, fix, Some(&mut frame)).unwrap();
                assert!(s.reference.is_ok() && s.evidence.is_none());
                assert_eq!(s.output.command.limited, [0.; 4]);
                let (_, d) = s.output.assessment.unwrap();
                assert_eq!(d.unknown & 4, 4);
                assert_ne!(d.outcome, shadow::Outcome::Execute);
            } else {
                walk.step(&t, fix, None).unwrap();
            }
        }
    }
}
