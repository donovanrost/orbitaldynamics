//! Device synthesis and independent truth checks for stationary site metrology.
use super::*;
pub(crate) mod camera;
use verification::{Batch, Evidence, Noise, Optical, Stationary, inverse};
type Q = [f64; 4];
const ID: Q = [1., 0., 0., 0.];
const L: Cell = Cell {
    tracker: LOW.tracker,
    arw: LOW.arw,
    gm: LOW.gm,
    walk: 0.03,
    onset: 360,
    trial: Trial {
        design: Design::Verified,
        damping: true,
        reset: false,
        camera: None,
    },
    ..NOM
};

fn norm(v: V) -> f64 {
    v.iter().map(|x| x * x).sum::<f64>().sqrt()
}
pub(super) fn rotation(v: V) -> Q {
    // Exponential map through sixth order for small arcsecond inputs.
    let [x, y, z] = v.map(|a| (a / 7200.).to_radians());
    let s = x * x + y * y + z * z;
    let f = 1. + s * (-1. / 6. + s * (1. / 120. - s / 5040.));
    [
        1. + s * (-0.5 + s * (1. / 24. - s / 720.)),
        x * f,
        y * f,
        z * f,
    ]
}
fn distance(a: Q, b: Q) -> f64 {
    let [w, x, y, z] = product(a, inverse(b));
    norm([x, y, z]).atan2(w.abs()).to_degrees() * 7200.
}
fn signed(r: &mut Random, axes: [f64; 2]) -> Q {
    rotation(from_fn(|i| axes[i / 2] * r.draw().signum()))
}
fn noisy(q: Q, r: &mut Random, axes: [f64; 2]) -> Q {
    product(q, rotation(from_fn(|i| axes[i / 2] * r.normal())))
}
#[derive(Clone, Copy, Default)]
enum Shift {
    #[default]
    Stable,
    Inner,
    Before(f64),
    After(f64, Option<usize>),
}
#[derive(Clone, Copy)]
struct Case {
    name: &'static str,
    c: Cell,
    shift: Shift,
    datum: f64,
    reference: f64,
    local: bool,
}
const BASE: Case = Case {
    name: "nominal",
    c: L,
    shift: Shift::Stable,
    datum: 2.,
    reference: 1.,
    local: false,
};
fn optical_cases() -> Vec<Case> {
    let mut cases = vec![
        BASE,
        Case {
            name: "local",
            local: true,
            ..BASE
        },
        Case {
            name: "reference",
            reference: 2.,
            ..BASE
        },
        Case {
            name: "datum",
            datum: 5.,
            ..BASE
        },
        Case {
            name: "inner",
            shift: Shift::Inner,
            ..BASE
        },
    ];
    for (i, names) in [
        ["temporal-old", "temporal-high"],
        ["alignment-old", "alignment-high"],
        ["field-old", "field-high"],
    ]
    .into_iter()
    .enumerate()
    {
        for (name, level) in names.into_iter().zip([NOM, HIGH]) {
            let mut c = L;
            c.tracker[i] = level.tracker[i];
            cases.push(Case { name, c, ..BASE });
        }
    }
    for (name, x) in ["pre1.01", "pre2", "pre4", "pre8", "pre32", "pre64"]
        .into_iter()
        .zip(MULTIPLES)
    {
        cases.push(Case {
            name,
            shift: Shift::Before(x),
            ..BASE
        })
    }
    cases
}
const MULTIPLES: [f64; 6] = [1.01, 2., 4., 8., 32., 64.];
fn cases() -> Vec<Case> {
    let mut cases = optical_cases();
    for (name, x) in ["post1.01", "post2", "post4", "post8", "post32", "post64"]
        .into_iter()
        .zip(MULTIPLES)
    {
        cases.push(Case {
            name,
            shift: Shift::After(x, None),
            ..BASE
        })
    }
    for (i, name) in ["x", "y", "z", "diagonal"].into_iter().enumerate() {
        cases.push(Case {
            name,
            shift: Shift::After(1., (i < 3).then_some(i)),
            ..BASE
        })
    }
    for (name, c) in cells(L) {
        if matches!(
            name,
            "arw-"
                | "arw+"
                | "gm+"
                | "walk-"
                | "walk+"
                | "quant-"
                | "quant+"
                | "lag-"
                | "lag+"
                | "delay-"
                | "delay+"
                | "delayed_dropout"
        ) {
            cases.push(Case { name, c, ..BASE })
        }
    }
    for (name, c) in [
        (
            "loss+",
            Cell {
                onset: 361,
                loss: 10,
                ..L
            },
        ),
        ("gm0.1", Cell { gm: 0.1, ..L }),
        ("gm0.3", Cell { gm: 0.3, ..L }),
        ("walk0.3", Cell { walk: 0.3, ..L }),
        ("quant2", Cell { quant: 2., ..L }),
    ] {
        cases.push(Case { name, c, ..BASE })
    }
    cases
}

struct Calibration {
    optical: Optical,
    rotation: Q,
    alignment: f64,
    field: f64,
    residual: f64,
}
impl Case {
    fn pairs(self, r: &mut Random, pose: Q, datum: Q, device: Q, n: usize) -> Batch {
        let mut batch = Batch::default();
        let reference = product(pose, datum);
        let tracker = product(pose, device);
        for _ in 0..n {
            batch
                .add(
                    noisy(reference, r, [self.reference; 2]),
                    noisy(tracker, r, self.c.tracker[0]),
                )
                .unwrap();
        }
        batch
    }
    #[inline(never)]
    fn calibrate(self, seed: u64) -> Calibration {
        let mut r = Random(seed ^ 0xc0de_1a00);
        let datum = signed(&mut r, [self.datum; 2]);
        let align = signed(&mut r, self.c.tracker[1]);
        let mut actual = [ID; 5];
        let mut fit = [ID; 5];
        let mut temporal = Random(seed ^ 0xbec0_8300);
        for i in 0usize..5 {
            let mut pose = ID;
            if i > 0 {
                pose[0] = 0.984807753012208;
                pose[i.div_ceil(2)] = if i % 2 == 1 {
                    0.17364817766693033
                } else {
                    -0.17364817766693033
                };
            }
            let factor = if i == 0 && self.local { 4. } else { 1. };
            actual[i] = product(align, signed(&mut r, self.c.tracker[2].map(|x| factor * x)));
            fit[i] = self
                .pairs(&mut temporal, pose, datum, actual[i], 64)
                .fit::<Host>()
                .unwrap();
        }
        let mean = |panel: [Q; 5]| unit(from_fn(|i| panel.iter().map(|q| q[i]).sum()), f64::sqrt);
        let (a, b) = (mean(actual), mean(fit));
        let field = (0..5)
            .map(|i| distance(product(inverse(a), actual[i]), product(inverse(b), fit[i])))
            .fold(0., f64::max);
        let signs: V = from_fn(|_| r.draw().signum());
        let diagonal = |size: f64| rotation(signs.map(|s| s * size / 3f64.sqrt()));
        let device = match self.shift {
            Shift::Inner => product(diagonal(1.), actual[0]),
            Shift::Before(x) => product(diagonal(6. * x), fit[0]),
            _ => actual[0],
        };
        let optical = self
            .pairs(&mut Random(seed ^ 0xfab0_3300), ID, datum, device, 256)
            .verify::<Host>(fit[0])
            .unwrap();
        let rotation = match self.shift {
            Shift::After(x, axis) => {
                let target = match axis {
                    None => diagonal(6. * x),
                    Some(j) => rotation(from_fn(|i| if i == j { 6. * x * signs[i] } else { 0. })),
                };
                product(target, fit[0])
            }
            _ => device,
        };
        Calibration {
            optical,
            rotation,
            alignment: distance(a, b),
            field,
            residual: distance(device, fit[0]),
        }
    }
}
#[inline(never)]
fn characterize(c: Cell, seed: u64) -> [Noise; 2] {
    let mut rng = Random(seed);
    let devices = [Gyro::new(c, &mut rng), Gyro::new(c, &mut rng)];
    let mut noise = Random(seed ^ 0xaca0_9900);
    devices.map(|mut g| {
        let mut record = Stationary::default();
        for i in 1..=verification::SAMPLES {
            let m = g
                .read(c, &mut noise, i as u64 * SECOND, [[0.; 3]; 2], 0.)
                .end
                .unwrap();
            assert!(m.valid);
            record.add(m.value.0).unwrap();
        }
        record.finish::<Host>().unwrap()
    })
}
pub(super) struct Device {
    pub(super) evidence: Evidence,
    pub(super) rotation: Q,
}
impl Device {
    pub(super) fn encode(&self, b: &mut Vec<u8>) {
        let o = self.evidence.optical;
        b.extend(o.count.to_le_bytes());
        doubles(b, o.fit.into_iter().chain(o.residual).chain(o.scatter));
        for g in self.evidence.gyros {
            b.extend(g.count.to_le_bytes());
            doubles(
                b,
                g.increment
                    .into_iter()
                    .chain(g.deviation.into_iter().flatten()),
            );
        }
    }
}
fn micro(x: f64) -> u64 {
    (x * 1e6).round() as u64
}
// Independent seed blocks for emulated cross-build checks.
fn seeds(n: u64) -> std::ops::Range<u64> {
    match std::env::var("VERIFIED_SLICE") {
        Ok(s) => {
            let i = s.parse::<u64>().unwrap();
            assert!(i < 8);
            i * n / 8..(i + 1) * n / 8
        }
        Err(_) => 0..n,
    }
}
fn optical_grid() {
    println!("cell seed admitted residual alignment field measured miss");
    for case in optical_cases() {
        for seed in seeds(16384) {
            let m = case.calibrate(seed);
            println!(
                "{} {seed} {} {} {} {} {} {}",
                case.name,
                m.optical.admits() as u8,
                micro(m.residual),
                micro(m.alignment),
                micro(m.field),
                micro(norm(m.optical.residual)),
                (m.residual > 6.) as u8
            );
        }
    }
}
fn grey() -> Vec<Case> {
    // Single-parameter diagnostic points from the registered block variances.
    [
        ("grey-arw", Cell { arw: 0.005155, ..L }),
        ("grey-instability", Cell { gm: 0.05946, ..L }),
        ("grey-walk", Cell { walk: 0.10546, ..L }),
    ]
    .map(|(name, c)| Case { name, c, ..BASE })
    .into()
}
pub(crate) fn study(mode: &str, dir: Option<String>) {
    if mode == "optical" {
        return optical_grid();
    }
    if dir.is_none() {
        println!(
            "optical gyro residual measured adev1 adev128 adev1024 increment {HEADER} {MATCHED_COLUMNS}"
        )
    }
    let mut cache = std::collections::HashMap::new();
    for case in if mode == "grey" { grey() } else { cases() } {
        let c = case.c;
        if dir.is_some() && !matches!(case.name, "nominal" | "diagonal" | "pre2") {
            continue;
        }
        for seed in if dir.is_some() { 0..1 } else { seeds(256) } {
            let m = case.calibrate(seed);
            let key = (seed, [c.arw, c.gm, c.walk, c.quant].map(f64::to_bits));
            let gyros = *cache.entry(key).or_insert_with(|| characterize(c, seed));
            let d = Device {
                evidence: Evidence {
                    optical: m.optical,
                    gyros,
                },
                rotation: m.rotation,
            };
            let residual = distance(d.rotation, m.optical.fit);
            if let Shift::After(x, _) | Shift::Before(x) = case.shift {
                assert!((residual - 6. * x).abs() < 1e-9)
            }
            for paired in [false, true] {
                let r = simulate(c, seed, paired, Some(&d), None);
                if let Some(dir) = &dir {
                    let stem = format!("{dir}/verified-{}-{}", case.name, paired as u8);
                    fs::write(format!("{stem}.in"), r.input).unwrap();
                    fs::write(format!("{stem}.out"), r.output).unwrap();
                } else {
                    let max = |v: [V; 2]| micro(v.into_iter().flatten().fold(0., f64::max));
                    let [a, b, e] = from_fn(|i| max(gyros.map(|g| g.deviation[i])));
                    print!(
                        "{} {} {} {} {a} {b} {e} {} ",
                        m.optical.admits() as u8,
                        gyros.iter().all(Noise::admits) as u8,
                        micro(residual),
                        micro(norm(m.optical.residual)),
                        max(gyros.map(|g| g.increment))
                    );
                    r.score.report(case.name, seed, paired, Some(("V", true)))
                }
            }
        }
    }
}

#[test]
fn loss_windows_and_hidden_shifts() {
    let grid = cases();
    let cell = |name: &str| *grid.iter().find(|c| c.name == name).unwrap();
    assert_eq!(cell("loss+").c.onset, 361);
    assert_eq!(cell("delayed_dropout").c.onset, 360);
    let base = BASE.calibrate(0);
    assert!(base.optical.admits());
    assert!(base.residual < 6.);
    for name in ["pre1.01", "pre64"] {
        assert!(!cell(name).calibrate(0).optical.admits());
    }
    let hidden = cell("post32").calibrate(0);
    assert_eq!(hidden.optical.fit, base.optical.fit);
    assert_eq!(hidden.optical.residual, base.optical.residual);
    assert!((distance(hidden.rotation, hidden.optical.fit) - 192.).abs() < 1e-9);
}

#[test]
fn replay_recomputes_admission_and_checks_each_timestamp() {
    let m = BASE.calibrate(0);
    let d = Device {
        rotation: m.rotation,
        evidence: Evidence {
            optical: m.optical,
            gyros: characterize(L, 0),
        },
    };
    let run = simulate(L, 0, true, Some(&d), None);
    let start = MAGIC.len() + 2;
    for offset in [0, 4, 36, 60, 84, 88, 184, 188] {
        let mut bad = run.input.clone();
        bad[start + offset..start + offset + 8].copy_from_slice(&f64::NAN.to_le_bytes());
        assert!(Sensors::decode(&bad).is_err());
    }
    for i in 0..8 {
        let mut tape = Sensors::decode(&run.input).unwrap();
        let row = &mut tape.rows[360];
        let proof = tape.evidence.as_mut().unwrap();
        match i {
            0 => row.packet.mid.as_mut().unwrap().sample -= 1,
            1 => row.packet.end.as_mut().unwrap().sample -= 1,
            2 => row.second.mid.as_mut().unwrap().sample -= 1,
            3 => row.second.end.as_mut().unwrap().sample -= 1,
            4 => proof.optical.residual = [1.91, 0., 0.],
            5 => proof.optical.scatter[2] = 2.,
            6 => proof.gyros[0].increment[0] = 2.,
            _ => proof.gyros[1].deviation[2][2] = 0.041,
        }
        tape.walk(|s| {
            if s.tick.now == 360 * SECOND {
                assert!(!s.estimate.message.valid);
                assert_eq!(s.output.command.limited, [0.; 4]);
                assert_eq!(s.output.assessment.unwrap().1.unknown, 4);
            }
        })
        .unwrap()
    }
}

#[test]
#[ignore = "release cost including device synthesis"]
fn bench_cost() {
    use std::{hint::black_box, time::Instant};
    for _ in 0..7 {
        let start = Instant::now();
        for seed in 0..256 {
            black_box(BASE.calibrate(seed));
        }
        let optical = start.elapsed().as_nanos() / 256;
        let start = Instant::now();
        for seed in 0..16 {
            black_box(characterize(L, seed));
        }
        println!(
            "optical {optical} ns stationary {} ns",
            start.elapsed().as_nanos() / 16
        );
    }
}
