//! Private closed-loop recorder. No simulator code or truth in the replay executable.
use super::tape::*;
use orbital_bench_observation::*;
use std::fs;
use tag::{Gps, Quality, Scenario, ScenarioEpoch, Source, TagV1};

struct Noise(u64);
impl Noise {
    fn uniform(&mut self) -> f64 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1);
        ((self.0 >> 32) as f64 + 0.5) / 4294967296.
    }
    fn normal(&mut self) -> f64 {
        // Quantize only the fixture draw to keep last-bit libm differences out.
        let x = (-2. * self.uniform().ln()).sqrt() * (std::f64::consts::TAU * self.uniform()).cos();
        (x * 1e9).round() / 1e9
    }
}

fn doubles(b: &mut Vec<u8>, xs: impl IntoIterator<Item = f64>) {
    for x in xs {
        b.extend(x.to_le_bytes())
    }
}

fn generate() -> (Vec<u8>, Vec<u8>) {
    let plan = include_bytes!("../fixtures/plan.bin");
    let gps = i64::from_le_bytes(plan[..8].try_into().unwrap());
    let mut b = HEADER.to_vec();
    b.extend(SECOND.to_le_bytes());
    b.extend(gps.to_le_bytes());
    let mut truth = Vec::new();
    let mut rng = Noise(73);
    let mut factor = [0.; 21];
    for (i, s) in SIGMA.iter().enumerate() {
        factor[i * (i + 3) / 2] = *s;
    }
    let mut prior = nav::Prior {
        tag: gps,
        last_accepted: gps,
        state: [0.; 6],
        factor,
    };
    let mut fixes = Vec::new();
    let csv = include_str!("../../../../orbital_estimation/test/fixtures/full_force_pv.csv");
    for (i, line) in csv.lines().take(7).enumerate() {
        let mut row = line.split(',');
        assert_eq!(
            row.next().unwrap().parse::<usize>().unwrap(),
            820929600 + 60 * i
        );
        let pv: [f64; 6] = std::array::from_fn(|_| row.next().unwrap().parse().unwrap());
        doubles(&mut truth, pv);
        let value = std::array::from_fn(|j| pv[j] + rng.normal() * SIGMA[j]);
        let tag = gps + i as i64 * nav::MINUTE;
        b.extend(tag.to_le_bytes());
        if i == 0 {
            prior.state = value;
            b.extend(tag.to_le_bytes());
            doubles(&mut b, value.into_iter().chain(factor));
        } else {
            doubles(&mut b, value);
            let mut covariance = [[0.; 6]; 6];
            for (j, s) in SIGMA.iter().enumerate() {
                covariance[j][j] = s * s;
            }
            fixes.push(nav::Fix {
                tag,
                value,
                covariance,
            });
        }
    }
    b.extend(&plan[8..]);
    let mut sim = Observation::<Host>::new(ScenarioEpoch(Gps(gps)), &prior).unwrap();
    let (mut angle, mut rate, mut h) = (0.04_f64, 0., [0.; 4]);
    for k in 0..=END {
        doubles(&mut truth, [angle, rate].into_iter().chain(h));
        let now = k as u64 * SECOND;
        // 10 microdegree bias plus +/- 30 microdegrees. Bound allows 10 more.
        let half = (angle + ((rng.uniform() - 0.5) * 60e-6 + 10e-6).to_radians()) * 0.5;
        assert!(half.abs() < 0.03);
        // Fixed-order Taylor series on this small interval, remainder < 2e-17.
        let x = half * half;
        let c = 1. + x * (-0.5 + x * (1. / 24. + x * (-1. / 720. + x / 40320.)));
        let s = half * (1. + x * (-1. / 6. + x * (1. / 120. + x * (-1. / 5040. + x / 362880.))));
        let estimate = control::Estimate {
            attitude: [c, 0., 0., s],
            body_rate: [0., 0., rate + (rng.uniform() - 0.5) * 2e-7],
        };
        let feedback = [0., 0., h[2] + 1e-7, h[3] - 1e-7];
        let reference = [1., 0., 0., 0., 0., 0., 0., 0., 0., 0.];
        let t = Tick {
            now,
            attitude: TagV1 {
                sample: Scenario(now),
                valid_through: Scenario(now + 1000),
                quality: Quality::Valid,
                source: Source::ReferenceStandIn,
            },
            arrival: now,
            bound_udeg: 50,
            estimate,
            feedback,
            reference: reference.into(),
        };
        for n in [t.now, t.attitude.sample.0, t.attitude.valid_through.0] {
            b.extend(n.to_le_bytes())
        }
        b.push(t.attitude.quality as u8);
        b.extend(t.arrival.to_le_bytes());
        b.extend(t.bound_udeg.to_le_bytes());
        doubles(
            &mut b,
            estimate
                .attitude
                .into_iter()
                .chain(estimate.body_rate)
                .chain(feedback)
                .chain(reference),
        );
        let fix = if k > 0 && k % 60 == 0 {
            Some(&fixes[k / 60 - 1])
        } else {
            None
        };
        let out = sim.step(&t, fix, None).unwrap();
        if k == END {
            assert_eq!(out.mode, Mode::Terminal);
            break;
        }
        assert_eq!(out.mode, Mode::Active);
        let cmd = out.command;
        let [a, b, c, d] = cmd.limited;
        assert!(
            a.abs() < 1e-15 && b.abs() < 1e-15 && cmd.body[..2].iter().all(|x| x.abs() < 1e-15)
        );
        for (actual, expected) in cmd.reaction.into_iter().zip([-a, -b, -(c + d)]) {
            assert!((actual - expected).abs() < 1e-15);
        }
        let accel = -(c + d) / 5.;
        angle += rate + 0.5 * accel;
        rate += accel;
        for (p, u) in h.iter_mut().zip(cmd.limited) {
            *p += u;
            assert!(p.abs() < 0.2)
        }
        assert!((5. * rate + h[2] + h[3]).abs() < 1e-12);
    }
    (b, truth)
}

fn compare(path: &str, bytes: &[u8]) {
    if std::env::var("UPDATE_OBSERVATION").as_deref() == Ok("1") {
        fs::write(path, bytes).unwrap()
    }
    let expected = fs::read(path).unwrap();
    assert_eq!(expected.len(), bytes.len(), "{path}");
    if let Some(i) = expected.iter().zip(bytes).position(|(a, b)| a != b) {
        panic!("{path} diverged at byte {i}")
    }
}

#[test]
fn regenerate() {
    let (b, truth) = generate();
    compare("fixtures/input.bin", &b);
    compare("fixtures/truth.bin", &truth);
    compare(
        "fixtures/output.bin",
        &replay(&Tape::decode(&b, Case::Nominal).unwrap()),
    );
}

fn difference(expected: &[u8], actual: &[u8]) -> Option<(usize, &'static str, usize)> {
    let mut offset = 4;
    if expected.get(..4) != actual.get(..4) {
        return Some((0, "header", 0));
    }
    for k in 0..=END {
        for (name, n) in [
            ("mode", 1),
            ("body", 24),
            ("reaction", 24),
            ("requested", 32),
            ("limited", 32),
            ("clips", 4),
            ("navigation", if k % 60 == 0 { 284 } else { 0 }),
            ("assessment", if matches!(k, 300 | 360) { 394 } else { 0 }),
        ] {
            for j in 0..n {
                if expected.get(offset + j) != actual.get(offset + j) {
                    return Some((k, name, j));
                }
            }
            offset += n;
        }
    }
    (actual.len() != expected.len()).then_some((END, "length", offset))
}

#[test]
fn replay_and_faults() {
    use Case::*;
    use shadow::Outcome::*;
    let input = fs::read("fixtures/input.bin").unwrap();
    let golden = fs::read("fixtures/output.bin").unwrap();
    for case in [
        Nominal, Exact, Lapse, Expired, Before, Overflow, Stale, Fix, Rate,
    ] {
        let t = Tape::decode(&input, case).unwrap();
        let bytes = replay(&t);
        assert_eq!(bytes, replay(&t));
        if matches!(case, Before | Overflow) {
            assert_eq!(
                bytes,
                if case == Before {
                    b"ERR\x01\x01"
                } else {
                    b"ERR\x01\x02"
                }
            );
            continue;
        }
        let diff = difference(&golden, &bytes);
        match case {
            Nominal => assert_eq!(diff, None),
            Rate => assert_eq!(diff, Some((17, "body", 16))),
            Fix => assert_eq!(diff.unwrap().0, 60),
            Stale => assert_eq!(diff, Some((360, "mode", 0))),
            _ => assert_eq!(diff.unwrap().0, if case == Expired { 60 } else { 120 }),
        }
        t.walk(|k, o| {
            if k == END {
                assert_eq!(o.mode, Mode::Terminal)
            }
            if k == 360 && case == Stale {
                assert_eq!(o.mode, Mode::Stale);
                assert_eq!(o.command.limited, [0.; 4]);
            }
            if let Some((coverage, d)) = o.assessment {
                let (attempt, e, tag) = o.navigation.unwrap();
                assert_eq!(attempt.status, e.outcome.status);
                assert_eq!(tag.sample, Scenario(k as u64 * SECOND));
                let expected = match (k, case) {
                    (300, _) => (Coverage::Covered, Defer, 20, 0),
                    (360, Lapse) => (Coverage::Uncovered, Inhibit, 13, 256),
                    (360, Expired) => (Coverage::Invalid, Inhibit, 13, 256),
                    (360, Stale) => (Coverage::Covered, Defer, 23, 4),
                    _ => (Coverage::Covered, Execute, 27, 0),
                };
                assert_eq!(
                    (coverage, d.outcome, d.reasons, d.unknown),
                    (expected.0, expected.1, 1 << expected.2, expected.3)
                );
                assert_eq!(d.deadline, (d.outcome == Defer).then_some(380 * SECOND));
                assert_eq!(d.proposal.unwrap()[66], (d.outcome == Execute) as u8);
                if k == 360 {
                    match case {
                        Exact | Lapse => {
                            assert_eq!(e.outcome.status, nav::Status::Missing);
                            assert_eq!(tag.valid_through, Scenario(360 * SECOND));
                        }
                        Expired => assert_eq!(e.outcome.status, nav::Status::Expired),
                        _ => assert_eq!(e.outcome.status, nav::Status::Accepted),
                    }
                }
            }
        })
        .unwrap();
    }
}

#[test]
fn invalid_inputs_fail_closed() {
    let input = fs::read("fixtures/input.bin").unwrap();
    assert!(Tape::decode(&input[1..], Case::Nominal).is_err());
    assert!(Tape::decode(&input[..input.len() - 1], Case::Nominal).is_err());
    let mut t = Tape::decode(&input, Case::Nominal).unwrap();
    t.ticks[0].arrival = 1;
    assert_eq!(t.walk(|_, _| {}), Err(IntegrationError::Time));
    t.ticks[0].arrival = 0;
    t.ticks[360].attitude.quality = Quality::Invalid;
    t.walk(|k, o| {
        if k == 360 {
            assert_eq!(o.mode, Mode::Invalid);
            assert_eq!(o.command.limited, [0.; 4]);
            assert_eq!(o.assessment.unwrap().1.reasons, 1 << 23);
        }
    })
    .unwrap();
    t.ticks[360].attitude.quality = Quality::Valid;
    t.ticks[360].attitude.valid_through = Scenario(360 * SECOND);
    t.frames[1][shadow::layout::HI..shadow::layout::HI + 8]
        .copy_from_slice(&(360 * SECOND + 1).to_le_bytes());
    t.walk(|k, o| {
        if k == 360 {
            assert_eq!(o.mode, Mode::Active);
            assert_eq!(o.assessment.unwrap().1.reasons, 1 << 23);
        }
    })
    .unwrap();
}
