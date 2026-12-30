use super::*;
use orbital_foundation_rotation::Vector3;
#[path = "faults.rs"]
mod faults;
use faults::{Check, Record};
use std::{hint::black_box, time::Instant};

#[derive(Clone, Copy, Debug, PartialEq)]
enum Driver {
    Floor,
    Reuse,
    Spatial,
    Wide,
    Mekf,
}
#[derive(Clone, Copy, Debug, PartialEq)]
enum Cell {
    Fresh,
    Ten,
    Twenty,
    Early,
    Delay(u64, usize),
    Offset(f64),
    Gyro,
    Both,
    Reset,
    Step,
    Persistent(f64),
    DelayedStep,
    DelayedPersistent,
    NoGap,
    Secondary,
    Common,
    Loss,
}
use Cell::*;
use Driver::*;
const NOMINAL: [Cell; 14] = [
    Fresh,
    Ten,
    Twenty,
    Early,
    Delay(300_000_000, 0),
    Delay(1_500_000_000, 0),
    Delay(300_000_000, 10),
    Delay(1_500_000_000, 10),
    Offset(0.),
    Offset(1e-5),
    Offset(3e-5),
    Gyro,
    Both,
    Reset,
];

#[derive(Default, Debug)]
struct Metrics {
    record: Record,
    drift: f64,
    gap_bound: u64,
    gap_invalid: usize,
    gap_error: f64,
    peak: f64,
    rms: f64,
    margin: f64,
    knowledge: f64,
    coast: f64,
    clips: [usize; 3],
    suppressed: usize,
    misses: usize,
    gap_misses: usize,
    first_miss: Option<usize>,
    valid: usize,
    reacquire: Option<usize>,
    resume: Option<usize>,
    first: Option<usize>,
}
fn run_cell<const SCORE: bool>(cfg: &Config, seed: u64, driver: Driver, cell: Cell) -> Metrics {
    simulate::<SCORE, false>(cfg, seed, driver, cell, Check::Baseline)
}

fn simulate<const SCORE: bool, const TRACE: bool>(
    cfg: &Config,
    seed: u64,
    driver: Driver,
    cell: Cell,
    check: Check,
) -> Metrics {
    let mut src = Source::new(seed);
    let mut second = (check == Check::Dual).then(|| Second::new(&mut src));
    let mut monitor = check.monitor(cfg);
    let scale = if driver == Floor { 0.001 } else { 1. };
    let cell = if driver == Floor { Fresh } else { cell };
    let mut begin = src.start;
    let mut latency = 0;
    let length = match cell {
        Ten | Gyro | Both => 10,
        Twenty | Step | Persistent(_) | Secondary | Common | Loss => 20,
        DelayedStep | DelayedPersistent => {
            latency = 1_500_000_000;
            20
        }
        Early => {
            begin = 20;
            10
        }
        Delay(ns, gap) => {
            latency = ns;
            gap
        }
        Offset(magnitude) => {
            let n = norm(src.bias);
            src.bias = Vector3(src.bias.0.map(|x| x * magnitude / n));
            10
        }
        Reset => {
            begin = 200;
            0
        }
        Fresh | NoGap => 0,
    };
    if driver == Floor {
        src.bias = Vector3::ZERO;
    }
    let delay = latency.div_ceil(T) as usize;
    let mut queue = [None; 3];
    let mut p = start(Scenario::default());
    let scenario = Scenario {
        ticks: 400,
        ..Scenario::default()
    };
    let mut physics = if SCORE {
        Score::new(cfg, p)
    } else {
        Score::empty(p)
    };
    let mut mid = p.rate;
    let mut caller = Caller::default();
    let mut command = Command::default();
    let mut stage = [Staged::default(); N];
    let mut filter = Filter::default();
    let mut m = Metrics {
        margin: f64::INFINITY,
        ..Metrics::default()
    };
    for k in 0..=400 {
        let gap = (begin..begin + length).contains(&k);
        let gyro_lost = gap && matches!(cell, Gyro | Both | Loss);
        let step = match cell {
            Step | Common | DelayedStep if gap => 0.001,
            Persistent(x) if k >= begin => x,
            NoGap | DelayedPersistent if k >= begin => 0.001,
            _ => 0.,
        };
        let bias = src.bias;
        if step != 0. {
            src.bias.0[0] += step;
        }
        let mut packet = src.packet(k, p.q, mid, p.rate, scale);
        src.bias = bias;
        let now = packet.now;
        let mut obs = packet.tracker.unwrap();
        obs.arrival += latency;
        queue[(k + delay) % 3] = Some((obs, packet.end.unwrap().value));
        let delivery = queue[k % 3].take().filter(|_| !gap || cell == Gyro);
        packet.tracker = delivery.map(|(q, _)| q);
        if gyro_lost {
            packet.mid = None;
            packet.end = None;
        }
        let feedback = p.h.map(|x| x + scale * src.feedback.draw(1e-4));
        let estimate = if driver == Mekf {
            if cell == Reset && k == begin {
                filter = Filter::default();
                if let Some(c) = &mut monitor {
                    c.reset();
                }
            }
            let o = if let Some(c) = &mut monitor {
                let pair = second.as_mut().map_or_else(Pair::default, |unit| {
                    let jump = if gap && matches!(cell, Secondary | Common) {
                        0.001
                    } else {
                        0.
                    };
                    unit.pair(&packet, mid, p.rate, jump)
                });
                let (out, e) = c.tick(&mut filter, packet, pair, Some(message(now, feedback)));
                if SCORE {
                    m.record.observe(k, begin, e);
                }
                out
            } else {
                filter.tick(packet)
            };
            if TRACE {
                m.record.output(&o, filter.current());
            }
            if SCORE {
                if k >= begin {
                    m.record.innovation(k - begin, &o);
                }
                if gyro_lost {
                    assert!(!o.message.valid);
                }
                if gap {
                    m.gap_bound = m.gap_bound.max(o.bound_udeg);
                    m.gap_invalid += usize::from(!o.message.valid);
                }
                if o.message.valid {
                    assert!(now - filter.fused().unwrap() <= 12 * T && o.bound_udeg <= 15000);
                    let err = score::pointing(o.message.value.attitude, p.q).1;
                    if k >= begin {
                        m.record.knowledge(k, gap, err, o.bound_udeg);
                    }
                    m.knowledge = m.knowledge.max(err);
                    if gap {
                        m.gap_error = m.gap_error.max(err);
                    }
                    if err * 1e6 > o.bound_udeg as f64 {
                        m.misses += 1;
                        if gap {
                            m.gap_misses += 1;
                            m.first_miss.get_or_insert(k);
                        }
                    }
                    m.valid += 1;
                    if k >= begin + length {
                        m.reacquire.get_or_insert(k - begin - length + 1);
                    }
                }
            }
            Some(o.message)
        } else {
            delivery
                .filter(|_| !gyro_lost)
                .map(|(q, body_rate)| Message {
                    sample: q.sample,
                    arrival: q.arrival,
                    valid: true,
                    value: Estimate {
                        attitude: q.value,
                        body_rate,
                    },
                })
        };
        let r = Motion::Constant(0.001).at(now);
        let input = Input {
            now,
            hold: if k == 400 { 0 } else { T },
            estimate,
            feedback: Some(message(now, feedback)),
            reference: Some(message(now, r)),
        };
        let policy = if driver == Spatial {
            Policy::Spatial
        } else {
            Policy::Reuse
        };
        let d = caller
            .tick_with(
                cfg,
                &input,
                &mut command,
                &mut stage,
                policy,
                if driver == Wide { 12 * T } else { 2 * T },
            )
            .unwrap();
        if SCORE {
            if TRACE {
                m.record.tick(
                    p,
                    Row {
                        input,
                        decision: d,
                        command,
                    },
                );
            }
            physics.tick(
                cfg,
                p,
                r,
                k,
                scenario,
                Row {
                    input,
                    decision: d,
                    command,
                },
            );
            let angle = score::pointing(r.attitude, p.q).1;
            if k >= 120 && angle > 0.05 {
                m.first.get_or_insert(k);
            }
            if k < 400 {
                if driver == Mekf && !estimate.unwrap().valid {
                    assert_eq!(d.mode, Mode::Suppressed);
                }
                if d.mode != Mode::Active {
                    assert_eq!(command.limited, [0.; N]);
                    if k >= begin {
                        m.suppressed += 1;
                        m.coast = m.coast.max(angle);
                    }
                } else if k >= begin + length {
                    m.resume.get_or_insert(k - begin - length + 1);
                }
            }
        }
        if k == 400 {
            break;
        }
        let before = p.h;
        let mut impulse = [0.; N];
        let mut observe = |u, reaction, dt| {
            if SCORE {
                physics.segment(cfg, u, reaction, command, dt, &mut impulse);
            }
        };
        p.hold(cfg, command.limited, 0.5, 2, &mut observe);
        mid = p.rate;
        p.hold(cfg, command.limited, 0.5, 2, observe);
        if SCORE {
            for i in 0..N {
                if impulse[i] != 0. && p.h[i].abs() == cfg.spec().vehicle.wheels[i].capacity_nms {
                    m.record.stops += 1;
                }
                assert!((p.h[i] - before[i] - impulse[i]).abs() <= 1e-15);
            }
        }
    }
    black_box(p);
    if SCORE {
        m.peak = physics.peak;
        m.rms = physics.rms();
        m.margin = physics.margin;
        m.clips = physics.clips;
        m.drift = physics.residual;
    }
    m
}

#[test]
fn interrupted_loop() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    for cell in [Ten, Gyro, Both, Reset, Step, Delay(1_500_000_000, 10)] {
        let m = run_cell::<true>(&cfg, Scenario::default().seed, Mekf, cell);
        assert!(m.margin >= 0.1 && m.clips[2] == 0);
        match cell {
            Ten | Delay(..) => assert_eq!(m.suppressed, 0),
            Gyro | Both => assert_eq!(m.suppressed, 12),
            Reset => assert_eq!(m.resume, Some(3)),
            Step => assert!(m.reacquire.unwrap() <= 6),
            _ => unreachable!(),
        }
    }
}
#[test]
#[ignore = "release paired study"]
fn comparisons() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    for cell in NOMINAL.into_iter().chain([Step]) {
        let mut paired = Vec::new();
        for driver in [Floor, Reuse, Spatial, Wide, Mekf] {
            if driver == Wide && cell != Ten || driver == Floor && cell != Fresh {
                continue;
            }
            let rows: Vec<_> = seeds()
                .map(|seed| run_cell::<true>(&cfg, seed, driver, cell))
                .collect();
            let dist = |f: fn(&Metrics) -> f64| ranks(&mut rows.iter().map(f).collect::<Vec<_>>());
            let pass = rows.iter().filter(|m| m.peak <= 0.05).count();
            let first = seeds()
                .zip(&rows)
                .find_map(|(seed, m)| m.first.map(|k| (seed, k)));
            let clips: [usize; 3] = from_fn(|i| rows.iter().map(|m| m.clips[i]).sum());
            let margin = rows.iter().map(|m| m.margin).fold(f64::INFINITY, f64::min);
            let interval = stats::wilson(pass);
            let valid = rows.iter().map(|m| m.valid).sum::<usize>();
            let misses = rows.iter().map(|m| m.misses).sum::<usize>();
            let first_miss = seeds()
                .zip(&rows)
                .find_map(|(seed, m)| m.first_miss.map(|k| (seed, k)));
            println!(concat!(
                "{:?} {:?} peak {:?} rms {:?} pass {} {:?} first {:?} margin {:.8} clips {:?}",
                " suppressed {:?} coast {:?} knowledge {:?} misses {}/{} in-gap {:?} first-gap-miss {:?}",
                " valid-return {:?} active-return {:?}"),
                cell,driver,dist(|m|m.peak),dist(|m|m.rms),pass,interval,first,margin,clips,
                dist(|m|m.suppressed as f64),dist(|m|m.coast),dist(|m|m.knowledge),misses,valid,
                dist(|m|m.gap_misses as f64),first_miss,
                dist(|m|m.reacquire.map_or(f64::INFINITY,|t|t as f64)),
                dist(|m|m.resume.map_or(f64::INFINITY,|t|t as f64)));
            println!(
                "drift {:.5e} gap radius {:?} invalid {:?} valid knowledge {:?}",
                rows.iter().map(|m| m.drift).fold(0., f64::max),
                dist(|m| m.gap_bound as f64),
                dist(|m| m.gap_invalid as f64),
                dist(|m| m.gap_error)
            );
            if cell == Ten {
                match driver {
                    Reuse | Spatial => paired.push(rows),
                    Mekf => {
                        for base in &paired {
                            stats::distribution(
                                "paired",
                                rows.iter().zip(base).map(|(x, y)| x.peak - y.peak),
                            );
                            println!();
                        }
                    }
                    _ => {}
                }
            }
        }
    }
}
#[test]
#[ignore = "release matched simulation timing"]
fn loop_cost() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let mut values: [Vec<f64>; 4] = Default::default();
    for round in 0..8 {
        for j in 0..4 {
            let i = if round % 2 == 0 { j } else { 3 - j };
            let start = Instant::now();
            for seed in seeds() {
                let check = [
                    Check::Baseline,
                    Check::Baseline,
                    Check::Momentum,
                    Check::Dual,
                ][i];
                black_box(simulate::<false, false>(
                    &cfg,
                    seed,
                    if i == 0 { Reuse } else { Mekf },
                    Fresh,
                    check,
                ));
            }
            let time = start.elapsed().as_secs_f64() * 1e9 / (401 * COUNT) as f64;
            if round > 0 {
                values[i].push(time);
            }
        }
    }
    for mut v in values {
        v.sort_by(f64::total_cmp);
        println!("loop ns {v:?}");
    }
}
