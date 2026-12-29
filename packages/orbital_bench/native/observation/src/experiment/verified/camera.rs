//! Synthetic payload reference and independent attitude scoring.
use super::*;
use crosscheck::{Check, Class, Reading, Status};
use orbital_foundation_rotation::Quaternion;

#[derive(Clone, Copy, PartialEq)]
enum Fault {
    Nominal,
    Monitor,
    Shared,
    Offset(f64, usize),
    Step(f64, usize),
    Absent,
    BatchGap,
    Gap,
    Sparse,
    Datum,
    Noisy,
    Mask,
}
use Fault::*;
fn cases(class: Class, open: bool) -> Vec<(String, Fault)> {
    let mut list = vec![("nominal".into(), Nominal), ("shared".into(), Shared)];
    for x in [0.5, 0.75, 0.9, 1., 1.01, 2., 4., 8., 32., 64.] {
        for (i, name) in ["x", "y", "z", "d"].iter().enumerate() {
            if open || class == Class::Precision || (x == 2. && i == 3) {
                list.push((format!("{name}{x}"), Offset(x, i)));
            }
        }
    }
    if class == Class::Precision {
        for (name, f) in [
            ("absent", Absent),
            ("batch", BatchGap),
            ("gap", Gap),
            ("sparse", Sparse),
        ] {
            list.push((name.into(), f));
        }
        if !open {
            for k in [305, 340, 365] {
                for x in [1.01, 2., 8., 32.] {
                    list.push((format!("step{x}-{k}"), Step(x, k)));
                }
            }
            for (name, f) in [
                ("blind", Step(32., 370)),
                ("datum", Datum),
                ("noise", Noisy),
                ("mask", Mask),
            ] {
                list.push((name.into(), f));
            }
        }
    }
    list
}

pub(crate) struct Scene {
    fault: Fault,
    initial: Q,
    target: Q,
    datum: Q,
    sigma: V,
    temporal: Random,
    loss: Random,
}
impl Scene {
    fn new(class: Class, fault: Fault, m: &Calibration, seed: u64) -> Self {
        let mut directions = Random(seed ^ 0x35df_9700);
        let signs: V = from_fn(|_| directions.draw().signum());
        let mut mounting = Random(seed ^ 0xc22b_8300);
        let cap = class.datum() * if fault == Datum { 2. } else { 1. };
        let datum = if fault == Mask {
            rotation(signs.map(|x| 2. * x))
        } else {
            signed(&mut mounting, [cap; 2])
        };
        let target = match fault {
            Offset(x, i) if i < 3 => {
                rotation(from_fn(|j| if i == j { 6. * x * signs[j] } else { 0. }))
            }
            Offset(x, _) | Step(x, _) => rotation(signs.map(|v| 6. * x * v / 3f64.sqrt())),
            Mask => rotation(signs.map(|v| 6.06 * v / 3f64.sqrt())),
            _ => ID,
        };
        Self {
            fault,
            initial: m.rotation,
            target: product(target, m.optical.fit),
            datum,
            sigma: class
                .noise()
                .map(|s| if fault == Noisy { 2. * s } else { s }),
            temporal: Random(seed ^ 0xa891_3c00),
            loss: Random(seed ^ 0x40b7_5500),
        }
    }
    pub(crate) fn tracker(&self, k: usize) -> Q {
        match self.fault {
            Step(_, at) if k >= at => self.target,
            Offset(..) | Mask => self.target,
            _ => self.initial,
        }
    }
    pub(crate) fn read(&mut self, q: Q, k: usize) -> Option<Reading> {
        let n = rotation(self.sigma.map(|v| v * self.temporal.normal()));
        let delivery = k + 1;
        let lost = match self.fault {
            Absent => true,
            BatchGap => (200..=300).contains(&delivery),
            Gap => (305..=310).contains(&delivery),
            Sparse => delivery > 300 && self.loss.draw() < -0.8,
            _ => false,
        };
        (!lost).then(|| reading(k, product(product(q, self.datum), n)))
    }
}
fn reading(k: usize, value: Q) -> Reading {
    let sample = k as u64 * SECOND;
    Message {
        sample,
        arrival: sample + L.delay,
        valid: true,
        value: Quaternion(value),
    }
}

// Same temporal draws for every residual. Cancel the common pose in
// this static experiment, retaining the noncommuting correction order.
fn open_loop(
    seed: u64,
    class: Class,
    grid: &[(String, Fault)],
    base: &Calibration,
    shared: &Calibration,
) {
    let mut random = Random(seed ^ 0x58bb_1600);
    let noise: Vec<_> = (44..END)
        .map(|_| noisy(ID, &mut random, L.tracker[0]))
        .collect();
    for (name, f) in grid {
        let m = if *f == Shared { shared } else { base };
        let mut scene = Scene::new(class, *f, m, seed);
        let q = scene.tracker(0);
        let fit = m.optical.fit;
        let residual = distance(q, fit);
        let mut gate = Check::default();
        let mut admitted = false;
        let mut status = Status::Warmup;
        for (k, n) in (44..END).zip(&noise) {
            let tracker = (!matches!(k, 360 | 361))
                .then(|| reading(k, product(product(q, *n), inverse(fit))));
            let camera = scene.read(ID, k);
            status = gate.observe::<Host>(
                class,
                (k + 1) as u64 * SECOND,
                tracker.as_ref(),
                camera.as_ref(),
            );
            if k == 299 {
                admitted = status == Status::Checked && m.optical.admits();
            }
            if status.failed() || k == 299 && !matches!(f, Gap | Sparse | Monitor) {
                break;
            }
        }
        println!(
            "{class:?} {name} {seed} {} {} {} {} {status:?} {}",
            m.optical.admits() as u8,
            admitted as u8,
            micro(residual),
            (admitted && residual > 6. + 1e-8) as u8,
            gate.since()
        );
    }
}

fn baseline(m: &Calibration, gyros: [Noise; 2]) -> Device {
    Device {
        evidence: Evidence {
            optical: m.optical,
            gyros,
        },
        rotation: m.rotation,
    }
}
pub(crate) fn study(mode: &str, dir: Option<String>) {
    let open = matches!(mode, "cross-optical" | "cross-alarms");
    let reps = dir.is_some() || mode == "cross-representatives";
    let grids = [Class::Precision, Class::Narrow].map(|class| {
        (
            class,
            if mode == "cross-alarms" {
                vec![("monitor".into(), Monitor)]
            } else {
                cases(class, open)
            },
        )
    });
    if open {
        println!("class cell seed bench admitted residual miss status since");
    } else if dir.is_none() {
        println!(
            "class eligible300 eligible360 admitted residual jump status since coasts {HEADER} {MATCHED_COLUMNS}"
        );
    }
    for seed in if reps {
        0..1
    } else {
        seeds(if open { 16384 } else { 256 })
    } {
        let base = BASE.calibrate(seed);
        let shared = Case { datum: 5., ..BASE }.calibrate(seed);
        if open {
            for (class, grid) in &grids {
                open_loop(seed, *class, grid, &base, &shared);
            }
            continue;
        }
        let gyros = characterize(L, seed);
        for paired in [false, true] {
            let eligible = simulate(L, seed, paired, Some(&baseline(&base, gyros)), Option::None)
                .score
                .eligibility();
            for (class, grid) in &grids {
                for (name, f) in grid {
                    if reps
                        && (*class != Class::Precision
                            || !matches!(name.as_str(), "nominal" | "d2" | "step32-365"))
                    {
                        continue;
                    }
                    let m = if *f == Shared { &shared } else { &base };
                    let scene = Scene::new(*class, *f, m, seed);
                    let residual = distance(scene.tracker(0), m.optical.fit);
                    let jump = distance(scene.tracker(END), scene.tracker(0));
                    let mut c = L;
                    c.trial.camera = Some(*class);
                    let run = simulate(c, seed, paired, Some(&baseline(m, gyros)), Some(scene));
                    let s = &run.score;
                    let (status, since) = s.last.unwrap();
                    if let Some(dir) = &dir {
                        let stem = format!("{dir}/cross-{name}-{}", paired as u8);
                        fs::write(format!("{stem}.in"), run.input).unwrap();
                        fs::write(format!("{stem}.out"), run.output).unwrap();
                    } else {
                        print!(
                            "{class:?} {} {} {} {} {} {status:?} {since} {} ",
                            eligible[0] as u8,
                            eligible[1] as u8,
                            s.admitted as u8,
                            micro(residual),
                            micro(jump),
                            s.coasts
                        );
                        s.report(name, seed, paired, Some(("V", true)));
                    }
                }
            }
        }
    }
}

#[test]
fn measured_pairs_control_fusion_and_latch() {
    let m = BASE.calibrate(0);
    let mut c = L;
    c.trial.camera = Some(Class::Precision);
    let scene = Scene::new(Class::Precision, Nominal, &m, 0);
    let d = baseline(&m, characterize(L, 0));
    let mut run = simulate(c, 0, true, Some(&d), Some(scene));
    let mut tape = Sensors::decode(&run.input).unwrap();
    for row in &mut tape.rows[301..=303] {
        assert!(row.packet.tracker.is_some());
        row.camera = None;
    }
    tape.walk(|s| {
        let k = s.tick.now / SECOND;
        if (301..=302).contains(&k) {
            assert_eq!(s.estimate.event, control::estimator::Event::Coast);
            assert_eq!(s.status, Some(Status::Coast));
            assert!(s.estimate.message.valid);
        } else if k >= 303 {
            assert_eq!(s.status, Some(Status::Missing));
            assert_eq!(s.since, 303);
            assert!(!s.estimate.message.valid);
            assert_eq!(s.output.command.limited, [0.; 4]);
            if k == 360 {
                assert_eq!(s.output.assessment.unwrap().1.unknown, 4);
            }
        }
    })
    .unwrap();
    // The last camera record has a flag, two tags and a quaternion.
    let last = run.input.len() - 49;
    run.input[last] = 2;
    let flagged = Sensors::decode(&run.input).unwrap();
    flagged
        .walk(|s| {
            if s.tick.now == 370 * SECOND {
                assert_eq!(s.status, Some(Status::Coast));
                assert_eq!(s.estimate.event, control::estimator::Event::Coast);
            }
        })
        .unwrap();
    run.input[last + 1] ^= 1;
    assert!(Sensors::decode(&run.input).is_err());
    run.input[last + 1] ^= 1;
    // Corrupt only the last camera quaternion.
    let n = run.input.len();
    run.input[n - 8..].copy_from_slice(&f64::NAN.to_le_bytes());
    assert!(Sensors::decode(&run.input).is_err());
}
