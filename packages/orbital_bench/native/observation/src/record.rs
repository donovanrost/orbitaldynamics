//! Private closed-loop recorder. No simulator code or truth in the replay executable.
#![cfg_attr(not(feature = "recording-latency"), forbid(unsafe_code))]
#![deny(unsafe_code)]
use orbital_foundation_rotation::Quaternion;
use orbital_foundation_rotation::Vector3;
mod experiment;
#[cfg(feature = "recording-latency")]
#[allow(unsafe_code)]
mod measurement;
mod nadir;
mod study;
#[allow(dead_code)]
mod tape;
use monitor::{Drive, Precision};
use orbital_bench_observation::*;
use std::array::from_fn;
use std::fs;
use tag::{Gps, Quality, Scenario, ScenarioEpoch, Source, TagV1};
use tape::*;
use wheel_plant::Plant;

struct Random(u64);
impl Random {
    fn draw(&mut self) -> f64 {
        self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d049bb133111eb);
        ((z ^ (z >> 31)) >> 11) as f64 / 4503599627370496. - 1.
    }
    fn normal(&mut self) -> f64 {
        loop {
            let (x, y) = (self.draw(), self.draw());
            let r = x * x + y * y;
            if r > 0. && r < 1. {
                return x * (-2. * log(r) / r).sqrt();
            }
        }
    }
}
// Polar sampler. Reduce to [1,2), so the atanh argument is below 1/3.
fn log(r: f64) -> f64 {
    let e = (r.to_bits() >> 52) as i32 - 1023;
    let m = f64::from_bits((r.to_bits() & ((1 << 52) - 1)) | (1023 << 52));
    let x = (m - 1.) / (m + 1.);
    let sum = (0..18)
        .rev()
        .fold(0., |a, i| 1. / (2 * i + 1) as f64 + x * x * a);
    e as f64 * std::f64::consts::LN_2 + 2. * x * sum
}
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

#[derive(Default)]
struct Buffers {
    input: Vec<u8>,
    output: Vec<u8>,
    truth: Vec<u8>,
    fixes: Vec<nav::Fix>,
    ticks: Vec<Tick>,
    replay: Vec<u8>,
}

fn orbit(buffers: &mut Buffers) -> (Noise, nav::Prior) {
    let plan = include_bytes!("../fixtures/plan.bin");
    let gps = i64::from_le_bytes(plan[..8].try_into().unwrap());
    let b = &mut buffers.input;
    b.clear();
    b.extend(HEADER);
    b.extend(SECOND.to_le_bytes());
    b.extend(gps.to_le_bytes());
    let truth = &mut buffers.truth;
    truth.clear();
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
    let fixes = &mut buffers.fixes;
    fixes.clear();
    let csv = include_str!("../../../../orbital_estimation/test/fixtures/full_force_pv.csv");
    for (i, line) in csv.lines().take(7).enumerate() {
        let mut row = line.split(',');
        assert_eq!(
            row.next().unwrap().parse::<usize>().unwrap(),
            820929600 + 60 * i
        );
        let pv: [f64; 6] = std::array::from_fn(|_| row.next().unwrap().parse().unwrap());
        doubles(truth, pv);
        let value = std::array::from_fn(|j| pv[j] + rng.normal() * SIGMA[j]);
        let tag = gps + i as i64 * nav::MINUTE;
        b.extend(tag.to_le_bytes());
        if i == 0 {
            prior.state = value;
            b.extend(tag.to_le_bytes());
            doubles(b, value.into_iter().chain(factor));
        } else {
            doubles(b, value);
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
    (rng, prior)
}

const FIXED: [f64; 10] = [1., 0., 0., 0., 0., 0., 0., 0., 0., 0.];

fn store_packet(b: &mut Vec<u8>, packet: Option<Feedback>) {
    if let Some(f) = packet {
        doubles(b, f.value);
        b.extend(f.sample.to_le_bytes());
        b.extend(f.arrival.to_le_bytes());
        b.push(if f.valid { 1 } else { 2 });
    } else {
        b.extend([0; 49]);
    }
}

fn store(b: &mut Vec<u8>, t: &Tick) {
    for n in [t.now, t.attitude.sample.0, t.attitude.valid_through.0] {
        b.extend(n.to_le_bytes())
    }
    b.push(t.attitude.quality as u8);
    b.extend(t.arrival.to_le_bytes());
    b.extend(t.bound_udeg.to_le_bytes());
    doubles(
        b,
        t.estimate
            .attitude
            .0
            .into_iter()
            .chain(t.estimate.body_rate.0),
    );
    store_packet(b, t.feedback);
    b.push(t.missed as u8);
    doubles(b, FIXED);
    store_packet(b, t.rotor);
    doubles(b, t.drive.unwrap_or_default().impulse);
    b.push(t.drive.map_or(16, |d| d.inhibited));
}

fn tick(k: usize, estimate: control::Estimate, value: [f64; 4]) -> Tick {
    let now = k as u64 * SECOND;
    Tick {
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
        feedback: Some(Feedback {
            sample: now,
            arrival: now,
            valid: true,
            value,
        }),
        missed: false,
        rotor: None,
        drive: None,
        reference: control::decode_reference(FIXED),
    }
}

struct Recorder {
    sim: Observation<Host>,
    fixes: Vec<nav::Fix>,
    input: Vec<u8>,
    output: Vec<u8>,
}

impl Recorder {
    fn new(precision: Precision) -> (Self, Vec<u8>, Noise) {
        let mut buffers = Buffers::default();
        let (rec, rng) = Self::start(precision, &mut buffers);
        (rec, buffers.truth, rng)
    }
    fn start(precision: Precision, buffers: &mut Buffers) -> (Self, Noise) {
        let (rng, prior) = orbit(buffers);
        let mut input = std::mem::take(&mut buffers.input);
        input.push(precision as u8);
        input.reserve(309 * (END + 1));
        let mut output = std::mem::take(&mut buffers.output);
        output.clear();
        output.reserve(58000);
        output.extend(b"OUT\x04");
        let sim =
            Observation::<Host>::new(ScenarioEpoch(Gps(prior.tag)), &prior, precision).unwrap();
        (
            Self {
                sim,
                fixes: std::mem::take(&mut buffers.fixes),
                input,
                output,
            },
            rng,
        )
    }
    fn step(&mut self, k: usize, t: &Tick) -> Output {
        store(&mut self.input, t);
        let fix = if k > 0 && k.is_multiple_of(60) {
            Some(&self.fixes[k / 60 - 1])
        } else {
            None
        };
        let plan = include_bytes!("../fixtures/plan.bin");
        let mut frame: Option<shadow::Frame> = match k {
            300 => Some(plan[8..8 + shadow::SIZE].try_into().unwrap()),
            360 => Some(plan[8 + shadow::SIZE..].try_into().unwrap()),
            _ => None,
        };
        let o = self.sim.step(t, fix, frame.as_mut()).unwrap();
        encode(&mut self.output, &o);
        o
    }
    fn verify(&self, buffers: &mut Buffers) {
        let tape = Tape::decode_into(
            &self.input,
            Case::Nominal,
            std::mem::take(&mut buffers.ticks),
        )
        .unwrap();
        replay_into(&tape, &mut buffers.replay);
        assert_eq!(difference(&self.output, &buffers.replay), None);
        buffers.ticks = tape.ticks;
    }
}

struct Array;
impl wheel_plant::Geometry for Array {
    fn inertia(&self) -> [f64; 3] {
        [5.; 3]
    }
    fn axis(&self, i: usize) -> Vector3 {
        Vector3(from_fn(|j| f64::from(j == i.min(2))))
    }
    fn capacity(&self, _: usize) -> f64 {
        0.2
    }
}

fn axial(analytic: bool) -> (Recorder, Vec<u8>) {
    let (mut rec, mut truth, mut rng) = Recorder::new(Precision::Like);
    let mut p = Plant {
        q: Quaternion(small(0.04)),
        rate: Vector3::ZERO,
        h: [0.; 4],
    };
    let (mut angle, mut rate, mut h) = (0.04_f64, 0., [0.; 4]);
    for k in 0..=END {
        doubles(&mut truth, [angle, rate].into_iter().chain(h));
        let noise = ((rng.uniform() - 0.5) * 60e-6 + 10e-6).to_radians();
        let estimate = control::Estimate {
            attitude: if analytic {
                Quaternion(small(angle + noise))
            } else {
                p.q.product(Quaternion(small(noise)))
            },
            body_rate: Vector3([0., 0., rate + (rng.uniform() - 0.5) * 2e-7]),
        };
        let t = tick(k, estimate, [0., 0., h[2] + 1e-7, h[3] - 1e-7]);
        let out = rec.step(k, &t);
        if k == END {
            assert_eq!(out.mode, Mode::Terminal);
            break;
        }
        assert_eq!(out.mode, Mode::Active);
        let cmd = out.command;
        let [a, b, c, d] = cmd.limited;
        assert!(
            a.abs() < 1e-15 && b.abs() < 1e-15 && cmd.body.0[..2].iter().all(|x| x.abs() < 1e-15)
        );
        for (actual, expected) in cmd.reaction.0.into_iter().zip([-a, -b, -(c + d)]) {
            assert!((actual - expected).abs() < 1e-15);
        }
        if !analytic {
            let before = p.h;
            p.advance(&Array, cmd.limited, 1., 8, f64::sqrt, |_, _, _| {});
            study::physics(p, [0.; 3]);
            for ((now, old), u) in p.h.into_iter().zip(before).zip(cmd.limited) {
                assert!((now - old - u).abs() <= 1e-15);
            }
            angle = axial_angle(p.q.0);
            rate = p.rate.0[2];
            h = p.h;
            continue;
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
    rec.verify(&mut Buffers::default());
    (rec, truth)
}

// Only the small axial truth tape needs a signed angle. Avoid platform
// atan2 rounding in its bytes. The alternating series remainder for
// 2 atan(x) is at most 2 |x|^13 / 13 before floating-point roundoff.
fn axial_angle([w, _, _, z]: [f64; 4]) -> f64 {
    let x = z / w;
    assert!(w > 0. && x.abs() <= 0.021);
    let u = x * x;
    let tail = -1. / 7. + u * (1. / 9. - u / 11.);
    2. * x * (1. + u * (-1. / 3. + u * (1. / 5. + u * tail)))
}

#[test]
fn signed_axial_angle() {
    for i in -1024..=1024 {
        let x = i as f64 * 0.021 / 1024.;
        let q = Quaternion([1., 0., 0., x]).normalize_with(f64::sqrt).0.0;
        assert!((axial_angle(q) - 2. * q[3].atan2(q[0])).abs() <= 2e-17);
    }
}

fn small(angle: f64) -> [f64; 4] {
    let half = angle * 0.5;
    let x = half * half;
    let c = 1. + x * (-0.5 + x * (1. / 24. + x * (-1. / 720. + x / 40320.)));
    let s = half * (1. + x * (-1. / 6. + x * (1. / 120. + x * (-1. / 5040. + x / 362880.))));
    [c, 0., 0., s]
}

#[cfg(test)]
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
    let (rec, truth) = axial(false);
    let (oracle, analytic) = axial(true);
    for (i, (a, b)) in truth[336..]
        .as_chunks::<8>()
        .0
        .iter()
        .zip(analytic[336..].as_chunks::<8>().0.iter())
        .enumerate()
    {
        assert!(
            (f64::from_le_bytes(*a) - f64::from_le_bytes(*b)).abs()
                <= if i % 6 < 2 { 1e-12 } else { 1e-15 }
        );
    }
    let mut offset = 4;
    for k in 0..=END {
        let end = offset
            + 147
            + if k % 60 == 0 { 284 } else { 0 }
            + if matches!(k, 300 | 360) { 419 } else { 0 };
        let a = &rec.output[offset..end];
        let b = &oracle.output[offset..end];
        assert_eq!(a[0], b[0]);
        assert_eq!(a[113..], b[113..]);
        for (x, y) in a[1..113]
            .as_chunks::<8>()
            .0
            .iter()
            .zip(b[1..113].as_chunks::<8>().0.iter())
        {
            assert!((f64::from_le_bytes(*x) - f64::from_le_bytes(*y)).abs() <= 1e-12);
        }
        offset = end;
    }
    compare("fixtures/input.bin", &rec.input);
    compare("fixtures/truth.bin", &truth);
    compare("fixtures/output.bin", &rec.output);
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
            ("delivery", 20),
            ("indications", 10),
            ("navigation", if k % 60 == 0 { 284 } else { 0 }),
            ("assessment", if matches!(k, 300 | 360) { 419 } else { 0 }),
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
                    b"ERR\x04\x01"
                } else {
                    b"ERR\x04\x02"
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
                    _ => (Coverage::Covered, Execute, 28, 0),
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

fn main() {
    let arg = std::env::args().nth(1).expect("pilot or output directory");
    #[cfg(feature = "recording-latency")]
    if arg == "latency" {
        return study::latency::isolate();
    }
    #[cfg(feature = "recording-latency")]
    if arg == "counters" {
        return measurement::check();
    }
    #[cfg(feature = "recording-latency")]
    if arg == "field-latency" {
        return nadir::envelope::moving_field::latency();
    }
    if arg == "disturbed" {
        return nadir::envelope::moving_field::disturbed::run();
    }
    if arg == "field" {
        return nadir::envelope::moving_field::run();
    }
    if arg == "receiver" {
        return nadir::envelope::run();
    }
    if arg == "nadir" {
        return nadir::grid(std::env::args().nth(2).as_deref());
    }
    if matches!(
        arg.as_str(),
        "crosscheck" | "cross-alarms" | "cross-optical" | "cross-representatives"
    ) {
        return experiment::verified::camera::study(&arg, std::env::args().nth(2));
    }
    if matches!(arg.as_str(), "verified" | "optical" | "grey") {
        return experiment::verified::study(&arg, std::env::args().nth(2));
    }
    if arg == "matched" {
        return experiment::matched(std::env::args().nth(2));
    }
    if arg == "estimate" {
        return experiment::grid();
    }
    if arg == "approach" {
        study::approach();
    } else if arg == "pilot" {
        study::pilot();
    } else {
        study::grid(&arg);
    }
}

#[test]
fn raw_feedback_gate() {
    use Mode::*;
    let input = fs::read("fixtures/input.bin").unwrap();
    let mut tape = Tape::decode(&input, Case::Nominal).unwrap();
    for k in [0, 10, 11, 15, 16, 17, 18, 42] {
        tape.ticks[k].feedback = None;
    }
    for (k, x) in [
        (26, 0.2000001),
        (27, -0.2000001),
        (28, f64::NAN),
        (29, f64::INFINITY),
    ] {
        tape.ticks[k].feedback.as_mut().unwrap().value[0] = x;
    }
    for k in [38, 40] {
        tape.ticks[k].feedback.as_mut().unwrap().valid = false;
    }
    for k in [45, 46] {
        tape.ticks[k].feedback.as_mut().unwrap().sample = 44 * SECOND;
    }
    tape.ticks[47].feedback.as_mut().unwrap().sample = 43 * SECOND;
    tape.ticks[51].feedback.as_mut().unwrap().sample = 51 * SECOND - 1;
    tape.ticks[52].feedback = None;
    tape.ticks[53].feedback = None;
    tape.ticks[54].feedback = None;
    tape.walk(|k, o| {
        let mode = match k {
            0 | 17 | 18 | 26..=29 | 38 | 40 | 47 | 53 | 54 => Suppressed,
            19 | 30 | 39 | 41 | 48 | 55 => Recovering,
            END => Terminal,
            _ => Active,
        };
        assert_eq!(o.mode, mode, "tick {k}");
        assert_eq!(o.delivery.discarded, (45..=47).contains(&k));
        assert_eq!(
            o.delivery.cause,
            match k {
                0 => MISSING,
                17 | 18 | 47 | 53 | 54 => OLD,
                26..=29 | 38 | 40 => BAD,
                _ => 0,
            }
        );
        if matches!(mode, Suppressed | Recovering) {
            assert_eq!(o.command.limited, [0.; 4]);
        }
    })
    .unwrap();
    for arrival in [3 * SECOND - 1, 3 * SECOND + 1] {
        tape.ticks[3].feedback.as_mut().unwrap().arrival = arrival;
        tape.ticks[6].attitude.quality = Quality::Invalid;
        tape.ticks[6].feedback.as_mut().unwrap().valid = false;
        tape.ticks[8].attitude.sample = Scenario(7 * SECOND);
        tape.walk(|k, o| match k {
            3 => {
                assert_eq!(o.mode, Suppressed);
                assert_eq!(o.delivery.cause, CLOCK);
                assert!(o.delivery.discarded);
                assert_eq!(o.delivery.selected, Some((2 * SECOND, SECOND)));
                assert_eq!(o.command.limited, [0.; 4]);
            }
            4 | 7 => assert_eq!(o.mode, Recovering),
            5 | 9 => assert_eq!(o.mode, Active),
            6 => {
                assert_eq!(o.mode, Invalid);
                assert_eq!(o.delivery.cause, BAD);
                assert_eq!(o.delivery.remaining, 2);
            }
            8 => {
                assert_eq!(o.mode, Stale);
                assert_eq!(o.delivery.remaining, 1);
            }
            _ => {}
        })
        .unwrap();
    }
    let mut wrong = input;
    wrong[8] = Source::RecordedEstimate as u8;
    assert!(Tape::decode(&wrong, Case::Nominal).is_err());
}

#[test]
fn independent_channels_and_publication() {
    let mut t = tick(
        0,
        control::Estimate {
            attitude: Quaternion([1., 0., 0., 0.]),
            body_rate: Vector3::ZERO,
        },
        [0.; 4],
    );
    let (mut rec, _, _) = Recorder::new(Precision::Precise);
    t.rotor = t.feedback;
    t.missed = true;
    t.estimate.body_rate.0[0] = 0.01;
    let first = rec.step(0, &t);
    assert_ne!(first.command.limited[0], 0.);
    assert_eq!(first.indications.covered, [0, 0, 15, 0, 0]);
    let mut next = tick(1, t.estimate, [0.; 4]);
    next.rotor = next.feedback;
    next.drive = Some(Drive {
        impulse: [0., 2e-5, 2.1e-5, 0.],
        inhibited: 8,
    });
    next.rotor.as_mut().unwrap().value = [0., 2e-5, 2.1e-5, 0.00012];
    let out = rec.step(1, &next).indications;
    assert_eq!(out.covered, [15; 5]);
    assert_eq!(out.alarm, [0, 12, 8, 4, 8]);
    for k in 2..=7 {
        let mut t = tick(k, t.estimate, [0.; 4]);
        t.rotor = t.feedback;
        t.drive = Some(Drive::default());
        match k {
            2 => t.rotor.as_mut().unwrap().valid = false,
            3 => t.rotor.as_mut().unwrap().sample -= SECOND,
            4 => t.rotor.as_mut().unwrap().value[1] = f64::NAN,
            5 => t.rotor.as_mut().unwrap().arrival += 1,
            6 => t.feedback.as_mut().unwrap().sample += SECOND,
            _ => t.drive.as_mut().unwrap().impulse[2] = f64::INFINITY,
        }
        let out = rec.step(k, &t).indications;
        assert_eq!(
            out.covered,
            match k {
                2..=5 => [15, 0, 0, 15, 15],
                6 => [0; 5],
                _ => [0, 15, 15, 0, 15],
            }
        );
    }
}

#[test]
fn tracking_evidence_is_causal_and_bounded() {
    let input = fs::read("fixtures/input.bin").unwrap();
    let mut tape = Tape::decode(&input, Case::Nominal).unwrap();
    let decision = |t: &Tape| {
        let mut d = None;
        t.walk(|k, o| {
            if k == 360 {
                d = o.assessment.map(|x| x.1);
            }
        })
        .unwrap();
        d.unwrap()
    };
    let original = decision(&tape);
    tape.ticks[361].estimate.body_rate = Vector3([0.1; 3]);
    tape.ticks[360].estimate.attitude = Quaternion(tape.ticks[360].estimate.attitude.0.map(|x| -x));
    tape.ticks[360].reference.attitude.0[0] = -1.;
    assert_eq!(decision(&tape), original);
    let start = tape.ticks[360];
    tape.ticks[360].estimate.attitude = Quaternion([0., 1., 0., 0.]);
    assert_eq!(decision(&tape).reasons, 1 << 27);
    for i in 0..4 {
        tape.ticks[360] = start;
        let t = &mut tape.ticks[360];
        match i {
            0 => t.bound_udeg = 49,
            1 => t.bound_udeg = u64::MAX,
            2 => {
                t.reference.rate_inertial_rad_s =
                    orbital_foundation_rotation::RadPerSec::new(Vector3([1e-8, 0., 0.]))
            }
            _ => tape.frames[1][shadow::layout::DURATION..][..8]
                .copy_from_slice(&(11 * SECOND + 1).to_le_bytes()),
        }
        assert_eq!(decision(&tape).reasons, 1 << 23);
    }
    let mut moving = input;
    let rate = moving.len() - 309 + 147 + 32;
    moving[rate..rate + 8].copy_from_slice(&1e-8f64.to_le_bytes());
    assert!(Tape::decode(&moving, Case::Nominal).is_err());
}

#[test]
fn tracking_rejects_nonfinite_estimates_without_control() {
    let clean = tick(
        360,
        control::Estimate {
            attitude: Quaternion([1., 0., 0., 0.]),
            body_rate: Vector3::ZERO,
        },
        [0.; 4],
    );
    assert!(tracking::Envelope::initial::<Host>(&clean).is_some());
    for value in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
        for i in 0..7 {
            let mut t = clean;
            if i < 4 {
                t.estimate.attitude.0[i] = value;
            } else {
                t.estimate.body_rate.0[i - 4] = value;
            }
            assert!(
                tracking::Envelope::initial::<Host>(&t).is_none(),
                "component {i}, {value}"
            );
        }
    }
}

fn product(a: [f64; 4], b: [f64; 4]) -> [f64; 4] {
    Quaternion(a).product(Quaternion(b)).0
}
fn unit(q: [f64; 4], sqrt: impl FnOnce(f64) -> f64) -> [f64; 4] {
    Quaternion(q).normalize_with(sqrt).0.0
}
