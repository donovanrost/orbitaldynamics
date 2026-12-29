//! Closed-loop synthesis. Only stamped inboxes enter the replay.
use super::*;
use candidate::{Candidate, Design, Inbox, Trial};
use control::estimator::{Message, Packet, monitor::Pair};
use orbital_foundation_rotation::Quaternion;
use orbital_foundation_rotation::Vector3;
mod score;
pub(super) mod verified;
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
    gains: [f64; 4],
    trial: Trial,
}
const NOM: Cell = Cell {
    tracker: [[5.8, 38.4], [3.48, 23.04], [2.61, 17.28]],
    period: 1,
    delay: crosscheck::DELIVERY_NS,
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
    gains: [1.; 4],
    trial: Trial {
        design: Design::Original,
        damping: false,
        reset: false,
        camera: None,
    },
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
fn fault(nom: Cell, onset: usize, step: [f64; 2], late: bool) -> Cell {
    Cell {
        onset,
        step,
        late,
        loss: 20,
        delay: 0,
        ..nom
    }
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
                value: Vector3(value),
            })
        };
        Pair {
            mid: read(rates[0], SECOND / 2),
            end: read(rates[1], 0),
        }
    }
}
fn store_sensor<T, const N: usize>(
    b: &mut Vec<u8>,
    m: Option<Message<T>>,
    unwrap: impl FnOnce(T) -> [f64; N],
) {
    if let Some(m) = m {
        b.push(if m.valid { 1 } else { 2 });
        b.extend(m.sample.to_le_bytes());
        b.extend(m.arrival.to_le_bytes());
        doubles(b, unwrap(m.value))
    } else {
        b.push(0)
    }
}
impl Cell {
    fn applied(self, k: usize, mut u: [f64; 4]) -> [f64; 4] {
        if (360..370).contains(&k) {
            for (x, g) in u.iter_mut().zip(self.gains) {
                assert!((0.0..=1.).contains(&g));
                *x *= g;
            }
        }
        u
    }
}
struct Run {
    input: Vec<u8>,
    output: Vec<u8>,
    truth: Vec<u8>,
    score: Score,
    recurrence: Score,
}
fn run(c: Cell, seed: u64, paired: bool) -> Run {
    simulate(c, seed, paired, None, None)
}
fn simulate(
    c: Cell,
    seed: u64,
    paired: bool,
    bench: Option<&verified::Device>,
    mut scene: Option<verified::camera::Scene>,
) -> Run {
    let mut buffers = Buffers::default();
    let (_, prior) = orbit(&mut buffers);
    let plan = include_bytes!("../fixtures/candidate_plan.bin");
    let mut input = Vec::with_capacity(110000);
    input.extend(MAGIC);
    input.extend([paired as u8, c.trial.selector()]);
    if let Some(d) = bench {
        d.encode(&mut input)
    }
    input.extend(&buffers.input[..buffers.input.len() - 2 * shadow::SIZE]);
    input.extend(&plan[8..]);
    input.push(Precision::Like as u8);
    let mut output = Vec::with_capacity(100000);
    let mut truth = buffers.truth;
    let mut sim = Candidate::<Host>::new(
        ScenarioEpoch(Gps(prior.tag)),
        &prior,
        paired,
        c.trial,
        bench.map(|d| &d.evidence),
    )
    .unwrap();
    let mut p = Plant {
        q: Quaternion(small(0.04)),
        rate: Vector3::ZERO,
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
    let mut camera = None;
    let mut pending = [None; 3];
    let mut score = Score::default();
    let mut recurrence = Score::default();
    let mut alternate = Vec::new();
    let mut accepted = 0;
    for k in 0..=END {
        let now = k as u64 * SECOND;
        let gap = (c.onset..c.onset + c.loss).contains(&k);
        let [primary, second] =
            from_fn(|i| gyros[i].read(c, &mut rng, now, rates, if gap { c.step[i] } else { 0. }));
        let [x, y, z]: V = from_fn(|i| {
            ((if bench.is_some() { 0. } else { fixed[i] } + c.tracker[0][i / 2] * rng.normal())
                / 3600.)
                .to_radians()
                / 2.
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
                value: Quaternion(match bench {
                    Some(d) => product(
                        product(p.q.0, scene.as_ref().map_or(d.rotation, |s| s.tracker(k))),
                        verified::rotation([x, y, z].map(|v| 2. * v.to_degrees() * 3600.)),
                    ),
                    None => product(
                        p.q.0,
                        Quaternion([1., x, y, z]).normalize_with(f64::sqrt).0.0,
                    ),
                }),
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
            store_sensor(&mut input, m, |v| v.0)
        }
        store_sensor(&mut input, packet.tracker, |v| v.0);
        for m in [second.mid, second.end] {
            store_sensor(&mut input, m, |v| v.0)
        }
        store_packet(&mut input, wheel);
        if scene.is_some() {
            store_sensor(&mut input, camera, |v: Quaternion| v.0);
        }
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
        let mut s = sim
            .step(
                &Inbox {
                    camera,
                    packet,
                    second,
                    wheel,
                },
                fix,
                frame.as_mut(),
            )
            .unwrap();
        if let Some(scene) = &mut scene {
            camera = scene.read(p.q.0, k);
        }
        use control::estimator::Event;
        if c.trial.reset && k == 300 {
            assert_eq!(s.estimate.event, Event::Old);
            assert!(sim.fused().is_none());
            accepted = 0;
        }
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
        doubles(&mut truth, p.q.0.into_iter().chain(p.rate.0).chain(p.h));
        study::physics(p, [0.; 3]);
        if scene.is_none() || k >= 300 {
            score.observe(c, k, p, &s, sim.fused(), frame.as_ref());
        }
        if c.trial.damping && bench.is_none() {
            // The grant has no effects. Score both comparisons on exactly
            // the same history and verify the second selector independently.
            if let Some(f) = frame.as_mut() {
                s.forecast.trial.damping = false;
                let [_, w, a] =
                    tracking::evidence::<Host>(&s.tick, now, 10 * SECOND, Some(&s.forecast))
                        .unwrap();
                for (at, x) in [(shadow::layout::SPEED, w), (shadow::layout::GROWTH, a)] {
                    f[at..at + 8].copy_from_slice(&x.to_le_bytes());
                }
                s.output.assessment =
                    Some((Coverage::Covered, shadow::decide(&shadow::prepare(f))));
            }
            recurrence.observe(c, k, p, &s, sim.fused(), frame.as_ref());
            encode_sample(&mut alternate, &s);
        }
        if k < END {
            let lag = c.lag as f64 / 1e9;
            for rate in &mut rates {
                p.advance(
                    &Array,
                    c.applied(k, s.output.command.limited),
                    0.5 - lag,
                    4,
                    f64::sqrt,
                    |_, _, _| {},
                );
                *rate = p.rate.0;
                if lag > 0. {
                    p.advance(
                        &Array,
                        c.applied(k, s.output.command.limited),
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
    if c.trial.damping && bench.is_none() {
        let mut baseline = tape;
        baseline.trial.damping = false;
        compare(&alternate, &baseline.replay().unwrap());
    }
    Run {
        recurrence,
        input,
        output,
        truth,
        score,
    }
}

#[test]
fn regenerate_estimator() {
    for (name, c) in [
        ("nominal", NOM),
        ("step", fault(NOM, 350, [0.001, 0.], false)),
    ] {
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
    println!("{HEADER}");
    for (name, c) in cells(NOM) {
        ensemble(name, c);
    }
}
const HEADER: &str = "cell seed paired valid miss over basis alarms delay exposure suppressed recovered active peak checks unresolved drift_checks drift_miss ape eligible execute first coincident_k coincident_d coincident_c angle speed ambiguous decision300 decision360 covered300 covered360 knowledge300 knowledge360 tracking300 tracking360 ake300 ake360 k300 k360 x wt growth d0 d1 d2 d3 d4 d5 d6 d7 d8 d9 d10";
fn cells(nom: Cell) -> Vec<(&'static str, Cell)> {
    let mut cells = vec![
        ("nominal", nom),
        // Diagnostic: drop the first two deliveries after the assessment.
        ("delivery", Cell { onset: 360, ..nom }),
        ("benign", LOW),
        ("adverse", HIGH),
        (
            "noise",
            Cell {
                tracker: HIGH.tracker,
                arw: HIGH.arw,
                gm: HIGH.gm,
                walk: HIGH.walk,
                ..nom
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
                trial: Trial {
                    design: Design::Isotropic,
                    ..nom.trial
                },
                ..LOW
            },
        ),
        (
            "dropout",
            Cell {
                delay: 0,
                loss: 10,
                onset: 361,
                ..nom
            },
        ),
    ];
    for (i, lo, hi) in [
        (0, "white-", "white+"),
        (1, "alignment-", "alignment+"),
        (2, "spatial-", "spatial+"),
    ] {
        for (name, level) in [(lo, LOW), (hi, HIGH)] {
            let mut c = nom;
            c.tracker[i] = if level.tracker[i] == nom.tracker[i] {
                NOM.tracker[i]
            } else {
                level.tracker[i]
            };
            cells.push((name, c));
        }
    }
    macro_rules! sweep {
        ($($field:ident),*) => {
            $(
                cells.push((concat!(stringify!($field), "-"), Cell { $field: if nom.$field == LOW.$field { NOM.$field } else { LOW.$field }, ..nom }));
                cells.push((concat!(stringify!($field), "+"), Cell { $field: HIGH.$field, ..nom }));
            )*
        }
    }
    sweep!(delay, loss, arw, gm, walk, scale, quant, lag);
    cells.extend([
        ("period2", Cell { period: 2, ..nom }),
        ("period4", Cell { period: 4, ..nom }),
        (
            "limit-",
            Cell {
                limit: 0.001,
                ..nom
            },
        ),
        ("limit+", Cell { limit: 0.1, ..nom }),
    ]);
    if nom.trial.damping {
        cells.retain(|(name, _)| !matches!(*name, "delivery" | "reference"));
        cells.extend([
            (
                "reset",
                Cell {
                    trial: Trial {
                        reset: true,
                        ..nom.trial
                    },
                    ..nom
                },
            ),
            (
                "partial",
                Cell {
                    gains: [0., 0.5, 1., 0.25],
                    ..nom
                },
            ),
            (
                "complete",
                Cell {
                    gains: [0.; 4],
                    ..nom
                },
            ),
            (
                "delayed_dropout",
                Cell {
                    onset: 360,
                    loss: 10,
                    ..nom
                },
            ),
        ]);
        if nom.trial.design == Design::LowNoise {
            cells.push((
                "walk-mid",
                Cell {
                    walk: NOM.walk,
                    ..nom
                },
            ));
        }
        for (name, c) in &mut cells {
            if *name != "reset" {
                c.trial = nom.trial;
            }
        }
    }
    for (onset, names) in [
        (
            226,
            [
                "primary226",
                "secondary226",
                "common226",
                "small226",
                "late226",
            ],
        ),
        (
            350,
            [
                "primary350",
                "secondary350",
                "common350",
                "small350",
                "late350",
            ],
        ),
    ] {
        for (name, step) in names.into_iter().zip([
            [0.001, 0.],
            [0., 0.001],
            [0.001; 2],
            [0.0001, 0.],
            [0.001, 0.],
        ]) {
            cells.push((name, fault(nom, onset, step, name.starts_with("late"))));
        }
    }
    cells
}

const MATCHED_COLUMNS: &str = "design damping permissive acquired enabled reset_valid reset_active gap_k gap_grant gap_rate valid_holds rate_miss pose_miss settled rate ratio_w300 ratio_v300 ratio_e300 ratio_w360 ratio_v360 ratio_e360 first_window first_drift lag_miss";
pub(super) fn matched(dir: Option<String>) {
    // Independent, contiguous seed blocks for cross-profile emulation.
    let seeds = match std::env::var("MATCHED_SLICE") {
        Ok(value) => {
            let i = value.parse::<u64>().unwrap();
            assert!(i < 8 && dir.is_none());
            i * 32..(i + 1) * 32
        }
        Err(_) => 0..256,
    };
    if dir.is_none() {
        println!("{HEADER} {MATCHED_COLUMNS}");
    }
    for (arm, design) in [
        ("R", Design::Original),
        ("S", Design::Tracker),
        ("L", Design::LowNoise),
    ] {
        let mut nom = Cell {
            onset: 360,
            trial: Trial {
                design,
                damping: true,
                reset: false,
                camera: None,
            },
            ..NOM
        };
        if design != Design::Original {
            nom.tracker = LOW.tracker;
        }
        if design == Design::LowNoise {
            nom.arw = LOW.arw;
            nom.gm = LOW.gm;
            nom.walk = 0.03;
        }
        for (name, c) in cells(nom) {
            if let Some(dir) = &dir {
                if arm == "R" || !matches!(name, "nominal" | "primary350" | "reset") {
                    continue;
                }
                for paired in [false, true] {
                    let r = run(c, 0, paired);
                    let stem = format!("{dir}/matched-{arm}-{name}-{}", paired as u8);
                    fs::write(format!("{stem}.in"), r.input).unwrap();
                    fs::write(format!("{stem}.out"), r.output).unwrap();
                }
            } else {
                for seed in seeds.clone() {
                    for paired in [false, true] {
                        let r = run(c, seed, paired);
                        r.recurrence.report(name, seed, paired, Some((arm, false)));
                        r.score.report(name, seed, paired, Some((arm, true)));
                    }
                }
            }
        }
    }
}
fn ensemble(name: &str, c: Cell) {
    for seed in 0..256 {
        let single = run(c, seed, false);
        let pair = run(c, seed, true);
        single.score.report(name, seed, false, None);
        pair.score.report(name, seed, true, None);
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
            0 => tracker.value.0[0] = f64::NAN,
            1 => tracker.value = Quaternion([0.; 4]),
            2 => row.packet.tracker = previous,
            3 => tracker.sample -= 2 * SECOND,
            4 => tracker.arrival = row.packet.now + 1,
            5 => end.sample = row.packet.now - 10_000_001,
            6 => end.value.0[0] = 0.051,
            7 => end.valid = false,
            8 => row.second.end = None,
            9 => row.second.mid = None,
            10 => end.arrival -= 1,
            11 => end.value.0[2] = f64::INFINITY,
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

#[test]
fn fault_changes_delivery_and_step_only() {
    let nom = Cell {
        arw: LOW.arw,
        tracker: LOW.tracker,
        trial: Trial {
            design: Design::LowNoise,
            damping: true,
            reset: false,
            camera: None,
        },
        ..NOM
    };
    for (name, c) in cells(nom) {
        if c.step != [0.; 2] {
            assert_eq!(c.trial.selector(), nom.trial.selector(), "{name}");
            assert_eq!(
                (c.arw, c.tracker, c.delay, c.loss),
                (nom.arw, nom.tracker, 0, 20)
            );
        }
    }
}

#[test]
fn damping_never_uses_cached_momentum() {
    let mut tape = Sensors::decode(include_bytes!("../fixtures/nominal-input.bin")).unwrap();
    tape.trial.damping = true;
    tape.rows[300].wheel = None;
    tape.rows[360].wheel = tape.rows[359].wheel;
    tape.walk(|s| {
        if let Some((_, decision)) = s.output.assessment {
            assert!(s.estimate.message.valid);
            assert_eq!(s.output.mode, Mode::Suppressed);
            assert_eq!(s.output.command.limited, [0.; 4]);
            assert_eq!(decision.unknown & 4, 4);
        }
    })
    .unwrap();
}
