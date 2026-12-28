//! Closed-loop synthesis. Only stamped inboxes enter the replay.
use super::*;
use candidate::{Candidate, Inbox};
use control::estimator::{Message, Packet, monitor::Pair};
mod score;
use score::Score;

#[derive(Clone, Copy)]
struct Cell {
    // Temporal, fixed alignment and spatial amplitudes in arcseconds.
    tracker: [[f64; 2]; 3],
    period: usize,
    delay: u64,
    loss: usize,
    arw: f64,
    gm: f64,
    walk: f64,
    scale: f64,
    quant: f64,
    limit: f64,
    lag: u64,
    onset: usize,
    step: [f64; 2],
    late: bool,
    reference: bool,
}
const NOM: Cell = Cell {
    tracker: [[5.8, 38.4], [3.48, 23.04], [2.61, 17.28]],
    period: 1,
    delay: 300_000_000,
    loss: 2,
    arw: 0.0397,
    gm: 0.3,
    walk: 0.3,
    scale: 100.,
    quant: 1.,
    limit: 0.05,
    lag: 1_000_000,
    onset: 361,
    step: [0.; 2],
    late: false,
    reference: false,
};
const LOW: Cell = Cell {
    tracker: [[1.2, 0.8], [0.72, 0.48], [0.54, 0.36]],
    period: 1,
    delay: 0,
    loss: 0,
    arw: 0.005,
    gm: 0.03,
    walk: 0.,
    scale: 0.,
    quant: 0.,
    limit: 0.1,
    lag: 0,
    ..NOM
};
const HIGH: Cell = Cell {
    tracker: [[57.6, 172.8], [34.56, 103.68], [25.92, 77.76]],
    period: 4,
    delay: 1_500_000_000,
    loss: 10,
    arw: 0.17,
    gm: 3.,
    walk: 3.,
    scale: 1000.,
    quant: 10.,
    limit: 0.05,
    lag: 10_000_000,
    ..NOM
};
fn fault(onset: usize, step: [f64; 2], late: bool) -> Cell {
    Cell {
        onset,
        step,
        late,
        loss: 20,
        delay: 0,
        ..NOM
    }
}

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
type V = [f64; 3];
struct Gyro {
    bias: V,
    color: V,
    scale: V,
}
impl Gyro {
    fn new(c: Cell, r: &mut Random) -> Self {
        Self {
            bias: from_fn(|_| r.normal() * 1e-5),
            color: from_fn(|_| r.normal()),
            scale: from_fn(|_| 1. + c.scale * 1e-6 * r.draw().signum()),
        }
    }
    fn read(&mut self, c: Cell, r: &mut Random, now: u64, rates: [V; 2], step: f64) -> Pair {
        // exp(-1/100), rounded once for both hosts.
        const A: f64 = 0.9900498337491681;
        for i in 0..3 {
            self.bias[i] += r.normal() * (c.walk / 216000.).to_radians();
            self.color[i] = A * self.color[i] + (1. - A * A).sqrt() * r.normal();
        }
        let mut read = |w: V, age: u64| {
            let value: [f64; 3] = from_fn(|i| {
                let x = w[i] * self.scale[i]
                    + self.bias[i]
                    + (self.color[i] * c.gm / 3600. + r.normal() * c.arw / 60.).to_radians()
                    + if i == 0 { step } else { 0. };
                let q = c.quant * 1e-6;
                if q == 0. { x } else { (x / q).round() * q }
            });
            Some(Message {
                sample: now.checked_sub(age + c.lag)?,
                arrival: now,
                valid: value.iter().all(|x| x.abs() < c.limit),
                value,
            })
        };
        Pair {
            mid: read(rates[0], SECOND / 2),
            end: read(rates[1], 0),
        }
    }
}
fn store_sensor<const N: usize>(b: &mut Vec<u8>, m: Option<Message<[f64; N]>>) {
    if let Some(m) = m {
        b.push(if m.valid { 1 } else { 2 });
        b.extend(m.sample.to_le_bytes());
        b.extend(m.arrival.to_le_bytes());
        doubles(b, m.value)
    } else {
        b.push(0)
    }
}
struct Run {
    input: Vec<u8>,
    output: Vec<u8>,
    truth: Vec<u8>,
    score: Score,
}
fn run(c: Cell, seed: u64, paired: bool) -> Run {
    let mut buffers = Buffers::default();
    let (_, prior) = orbit(&mut buffers);
    let plan = include_bytes!("../fixtures/candidate_plan.bin");
    let mut input = Vec::with_capacity(110000);
    input.extend(MAGIC);
    input.extend([paired as u8, c.reference as u8]);
    input.extend(&buffers.input[..buffers.input.len() - 2 * shadow::SIZE]);
    input.extend(&plan[8..]);
    input.push(Precision::Like as u8);
    let mut output = Vec::with_capacity(100000);
    let mut truth = buffers.truth;
    let mut sim =
        Candidate::<Host>::new(ScenarioEpoch(Gps(prior.tag)), &prior, paired, c.reference).unwrap();
    let mut p = Plant {
        q: small(0.04),
        rate: [0.; 3],
        h: [0.; 4],
    };
    let mut rates = [[0.; 3]; 2];
    let mut rng = Random(seed);
    let mut gyros = [Gyro::new(c, &mut rng), Gyro::new(c, &mut rng)];
    let fixed: V = from_fn(|i| {
        c.tracker[1..]
            .iter()
            .map(|a| a[i / 2] * rng.draw().signum())
            .sum()
    });
    let mut pending = [None; 3];
    let mut score = Score::default();
    let mut accepted = 0;
    for k in 0..=END {
        let now = k as u64 * SECOND;
        let gap = (c.onset..c.onset + c.loss).contains(&k);
        let [primary, second] =
            from_fn(|i| gyros[i].read(c, &mut rng, now, rates, if gap { c.step[i] } else { 0. }));
        let [x, y, z]: V = from_fn(|i| {
            ((fixed[i] + c.tracker[0][i / 2] * rng.normal()) / 3600.).to_radians() / 2.
        });
        let delay = if c.late && k >= c.onset + c.loss {
            1_500_000_000
        } else {
            c.delay
        };
        if k.is_multiple_of(c.period) && !gap {
            pending[(k + delay.div_ceil(SECOND) as usize) % 3] = Some(Message {
                sample: now,
                arrival: now + delay,
                valid: true,
                value: product(p.q, unit([1., x, y, z], f64::sqrt)),
            });
        }
        let packet = Packet {
            now,
            mid: primary.mid,
            end: primary.end,
            tracker: pending[k % 3].take(),
        };
        let wheel = Some(Feedback {
            sample: now,
            arrival: now,
            valid: true,
            value: [p.h[0], p.h[1], p.h[2] + 1e-7, p.h[3] - 1e-7],
        });
        for m in [packet.mid, packet.end] {
            store_sensor(&mut input, m)
        }
        store_sensor(&mut input, packet.tracker);
        for m in [second.mid, second.end] {
            store_sensor(&mut input, m)
        }
        store_packet(&mut input, wheel);
        let fix = if k > 0 && k % 60 == 0 {
            Some(&buffers.fixes[k / 60 - 1])
        } else {
            None
        };
        let mut frame: Option<shadow::Frame> = match k {
            300 => Some(plan[8..8 + shadow::SIZE].try_into().unwrap()),
            360 => Some(plan[8 + shadow::SIZE..].try_into().unwrap()),
            _ => None,
        };
        let s = sim
            .step(
                Inbox {
                    packet,
                    second,
                    wheel,
                },
                fix,
                frame.as_mut(),
            )
            .unwrap();
        use control::estimator::Event;
        match s.estimate.event {
            Event::Accepted => accepted += 1,
            Event::Restart => accepted = 1,
            Event::GyroBreak | Event::Gated | Event::GyroFault | Event::Numerical => accepted = 0,
            _ => {}
        }
        if sim.fused().is_none_or(|t| now - t > 12 * SECOND) {
            accepted = 0;
        }
        if s.estimate.message.valid {
            assert!(
                accepted >= 2
                    && primary.end.is_some_and(|m| m.valid)
                    && primary.mid.is_some_and(|m| m.valid)
                    && (!paired || s.paired.count > 0)
            );
        }
        encode_sample(&mut output, &s);
        doubles(&mut truth, p.q.into_iter().chain(p.rate).chain(p.h));
        study::physics(p, [0.; 3]);
        score.observe(c, k, p, &s, sim.fused(), frame.as_ref());
        if k < END {
            let lag = c.lag as f64 / 1e9;
            for rate in &mut rates {
                p.advance(
                    &Array,
                    s.output.command.limited,
                    0.5 - lag,
                    4,
                    f64::sqrt,
                    |_, _, _| {},
                );
                *rate = p.rate;
                if lag > 0. {
                    p.advance(
                        &Array,
                        s.output.command.limited,
                        lag,
                        1,
                        f64::sqrt,
                        |_, _, _| {},
                    );
                }
            }
        }
    }
    let tape = Sensors::decode(&input).unwrap();
    let replay = tape.replay().unwrap();
    compare(&output, &replay);
    Run {
        input,
        output,
        truth,
        score,
    }
}

#[test]
fn regenerate_estimator() {
    for (name, c) in [("nominal", NOM), ("step", fault(350, [0.001, 0.], false))] {
        for paired in [false, true] {
            let mut r = run(c, 0, paired);
            if name == "nominal" {
                // Keep one paired tape and select the unmonitored replay at the caller.
                r.input[MAGIC.len()] = 1;
            }
            for (kind, data) in [("input", r.input), ("output", r.output), ("truth", r.truth)] {
                let arm = if paired { "pair" } else { "single" };
                let path = if name == "nominal" && kind != "output" {
                    format!("fixtures/nominal-{kind}.bin")
                } else {
                    format!("fixtures/{name}-{arm}-{kind}.bin")
                };
                if std::env::var_os("UPDATE_CANDIDATE").is_some() {
                    fs::write(&path, &data).unwrap()
                }
                compare(&data, &fs::read(&path).unwrap());
            }
        }
    }
}

fn compare(a: &[u8], b: &[u8]) {
    if a != b {
        panic!(
            "first different byte {:?}",
            a.iter()
                .zip(b)
                .position(|(x, y)| x != y)
                .unwrap_or(a.len().min(b.len()))
        )
    }
}
pub(super) fn grid() {
    println!(
        "cell seed paired valid miss over basis alarms delay exposure suppressed recovered active peak checks unresolved drift_checks drift_miss ape eligible execute first coincident_k coincident_d coincident_c angle speed ambiguous decision300 decision360 covered300 covered360 knowledge300 knowledge360 tracking300 tracking360 ake300 ake360 k300 k360 x wt growth d0 d1 d2 d3 d4 d5 d6 d7 d8 d9 d10"
    );
    let mut cells = vec![
        ("nominal", NOM),
        // Diagnostic: drop the first two deliveries after the assessment.
        ("delivery", Cell { onset: 360, ..NOM }),
        ("benign", LOW),
        ("adverse", HIGH),
        (
            "noise",
            Cell {
                tracker: HIGH.tracker,
                arw: HIGH.arw,
                gm: HIGH.gm,
                walk: HIGH.walk,
                ..NOM
            },
        ),
        (
            "reference",
            Cell {
                tracker: [
                    [control::estimator::ANGLE.to_degrees() * 3600.; 2],
                    [0.; 2],
                    [0.; 2],
                ],
                arw: control::estimator::RATE.to_degrees() * 60.,
                gm: 0.,
                limit: 0.05,
                reference: true,
                ..LOW
            },
        ),
        (
            "dropout",
            Cell {
                delay: 0,
                loss: 10,
                ..NOM
            },
        ),
    ];
    for (i, lo, hi) in [
        (0, "white-", "white+"),
        (1, "alignment-", "alignment+"),
        (2, "spatial-", "spatial+"),
    ] {
        for (name, level) in [(lo, LOW), (hi, HIGH)] {
            let mut c = NOM;
            c.tracker[i] = level.tracker[i];
            cells.push((name, c));
        }
    }
    macro_rules! sweep {
        ($($field:ident),*) => {
            $(
                cells.push((concat!(stringify!($field), "-"), Cell { $field: LOW.$field, ..NOM }));
                cells.push((concat!(stringify!($field), "+"), Cell { $field: HIGH.$field, ..NOM }));
            )*
        }
    }
    sweep!(delay, loss, arw, gm, walk, scale, quant, lag);
    cells.extend([
        ("period2", Cell { period: 2, ..NOM }),
        ("period4", Cell { period: 4, ..NOM }),
        (
            "limit-",
            Cell {
                limit: 0.001,
                ..NOM
            },
        ),
        ("limit+", Cell { limit: 0.1, ..NOM }),
    ]);
    for (name, c) in cells {
        ensemble(name, c);
    }
    for onset in [226, 350] {
        for (name, step) in [
            ("primary", [0.001, 0.]),
            ("secondary", [0., 0.001]),
            ("common", [0.001; 2]),
            ("small", [0.0001, 0.]),
            ("late", [0.001, 0.]),
        ] {
            ensemble(
                &format!("{name}{onset}"),
                fault(onset, step, name == "late"),
            );
        }
    }
}
fn ensemble(name: &str, c: Cell) {
    for seed in 0..256 {
        let single = run(c, seed, false);
        let pair = run(c, seed, true);
        single.score.report(name, seed, false);
        pair.score.report(name, seed, true);
        if name == "nominal" && pair.score.no_alarm() {
            compare(&single.truth, &pair.truth);
            compare(
                &single.input[MAGIC.len() + 1..],
                &pair.input[MAGIC.len() + 1..],
            );
            // Only the paired residual count differs on a clean row.
            let mut common = pair.output;
            let mut start = 0;
            for k in 0..=END {
                common[start + 3] = 0;
                start += 215
                    + if k % 60 == 0 { 284 } else { 0 }
                    + if matches!(k, 300 | 360) { 515 } else { 0 };
            }
            assert_eq!(start, common.len());
            compare(&single.output, &common);
        }
    }
}

#[test]
fn unknowns_suppress_control_and_shadow() {
    let bytes = include_bytes!("../fixtures/nominal-input.bin");
    assert!(Sensors::decode(&bytes[..bytes.len() - 1]).is_err());
    for i in 0..13 {
        let mut tape = Sensors::decode(bytes).unwrap();
        let previous = tape.rows[359].packet.tracker;
        let row = &mut tape.rows[360];
        let tracker = row.packet.tracker.as_mut().unwrap();
        let end = row.packet.end.as_mut().unwrap();
        match i {
            0 => tracker.value[0] = f64::NAN,
            1 => tracker.value = [0.; 4],
            2 => row.packet.tracker = previous,
            3 => tracker.sample -= 2 * SECOND,
            4 => tracker.arrival = row.packet.now + 1,
            5 => end.sample = row.packet.now - 10_000_001,
            6 => end.value[0] = 0.051,
            7 => end.valid = false,
            8 => row.second.end = None,
            9 => row.second.mid = None,
            10 => end.arrival -= 1,
            11 => end.value[2] = f64::INFINITY,
            _ => row.packet.mid = None,
        }
        tape.walk(|s| {
            if s.tick.now == 0 {
                assert_eq!(s.output.mode, Mode::Invalid);
            }
            if s.tick.now == 360 * SECOND {
                assert!(!s.estimate.message.valid);
                assert_eq!(s.output.mode, Mode::Invalid);
                assert_eq!(s.output.command.limited, [0.; 4]);
                let (_, d) = s.output.assessment.unwrap();
                assert_eq!(d.unknown, 4);
                assert_eq!(d.outcome, shadow::Outcome::Defer);
            }
        })
        .unwrap();
    }
}

#[test]
fn paired_escape_and_same_input_replay() {
    let mut tape = Sensors::decode(include_bytes!("../fixtures/step-single-input.bin")).unwrap();
    for paired in [false, true] {
        tape.paired = paired;
        let mut exposed = 0;
        tape.walk(|s| {
            let k = s.tick.now / SECOND;
            if (350..370).contains(&k) {
                exposed += usize::from(s.estimate.message.valid);
            }
            if k == 350 {
                assert_eq!(s.paired.alarm, paired)
            }
            if k == 360 {
                let (_, d) = s.output.assessment.unwrap();
                assert_eq!(d.unknown == 4, paired);
                assert_eq!(d.outcome, shadow::Outcome::Defer);
            }
        })
        .unwrap();
        assert_eq!(exposed, if paired { 0 } else { 12 });
    }
}

#[test]
#[ignore = "nominal acquisition diagnostic across all seeds"]
fn acquisition() {
    let mut times = Vec::new();
    for seed in 0..256 {
        let r = run(NOM, seed, true);
        let mut valid = None;
        let mut active = None;
        Sensors::decode(&r.input)
            .unwrap()
            .walk(|s| {
                if s.estimate.message.valid {
                    valid.get_or_insert(s.tick.now / SECOND);
                }
                if s.output.mode == Mode::Active {
                    active.get_or_insert(s.tick.now / SECOND);
                }
            })
            .unwrap();
        assert_eq!(valid, active);
        times.push(valid.unwrap());
    }
    times.sort_unstable();
    println!(
        "first valid and active in s: {} {} {}",
        times[127], times[243], times[255]
    );
}
