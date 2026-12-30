use orbital_foundation_rotation::{Quaternion, RadPerSec, Reference, Vector3};
#[path = "closed_loop/estimator.rs"]
mod estimator;
#[path = "closed_loop/policy.rs"]
mod policy;
#[path = "closed_loop/reader.rs"]
mod reader;
#[path = "closed_loop/replay.rs"]
mod replay;
#[path = "closed_loop/sim/mod.rs"]
mod sim;
#[allow(dead_code)]
mod support;

use orbital_attitude_control::*;
use policy::*;
use sim::*;

#[derive(Clone, Copy, Debug)]
struct Row {
    input: Input,
    decision: Decision,
    command: Command,
}

fn direct(
    cfg: &Config,
    e: &Estimate,
    h: &Wheels,
    r: &Reference,
    interval: Interval,
    cmd: &mut Command,
    stage: &mut [Staged],
) -> Decision {
    let observation = prepare(cfg, e, Demand::Track(r), h, interval, cmd.storage())
        .unwrap()
        .evaluate(stage)
        .unwrap();
    Decision {
        mode: Mode::Active,
        causes: 0,
        discarded: 0,
        observation: Some(observation),
    }
}

fn trial(s: Scenario) -> (Score, Vec<Row>) {
    let model = support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let (score, tape) = run::<false, true>(&cfg, s, 4);
    if !score.errors.is_empty() {
        println!(
            concat!(
                "angle {} noise {} delay {} gain {} peak {:.8} rms {:.8} ",
                "deviation {:.8} margin {:.6} H {:.3e} clips {:?} mismatch {} stops {:?}"
            ),
            s.angle,
            s.noisy,
            s.latency,
            s.gain,
            score.peak,
            score.rms(),
            score.delay_error,
            score.margin,
            score.residual,
            score.clips,
            score.mismatch,
            score.stops
        );
    }
    replay::replay(&cfg, &replay::capture(&tape)).unwrap();
    (score, tape)
}

#[test]
fn tracking() {
    for noisy in [false, true] {
        for (latency, gain) in [
            (0, 1.),
            (300_000_000, 1.),
            (1_500_000_000, 1.),
            (0, 0.8),
            (0, 1.2),
        ] {
            let (a, tape) = trial(Scenario {
                noisy,
                latency,
                gain,
                ..Scenario::default()
            });
            assert!(a.margin >= 0.1 && a.clips[2] == 0);
            assert!(
                a.delay_error
                    <= if noisy {
                        0.05
                    } else if gain != 1. {
                        0.02
                    } else {
                        0.001
                    }
            );
            if noisy && latency == 0 {
                assert!(a.rms() <= 0.02);
            }
            assert_eq!(a.mismatch > 0, gain != 1.);
            for (k, row) in tape.iter().enumerate() {
                let waiting = (k as u64) < latency.div_ceil(T);
                assert_eq!(
                    row.decision.causes,
                    if waiting {
                        NO_ESTIMATE | NO_FEEDBACK
                    } else {
                        0
                    }
                );
                assert_eq!(
                    row.decision.mode,
                    if waiting {
                        Mode::Suppressed
                    } else {
                        Mode::Active
                    }
                );
            }
        }
    }
}

#[test]
fn saturation() {
    // 65 degrees is a negative stress control. Verify physics and decisions
    // throughout loss of pointing, without assuming reacquisition.
    for (angle, rating) in [(20., f64::INFINITY), (20., 0.025), (65., f64::INFINITY)] {
        let (a, tape) = trial(Scenario {
            angle,
            noisy: true,
            rating,
            ..Scenario::default()
        });
        assert!(a.clips.iter().all(|&n| n > 0));
        let mut over = 0;
        let mut recovery = false;
        for row in tape {
            let invalid = row
                .input
                .feedback
                .unwrap()
                .value
                .iter()
                .any(|v| v.abs() > 0.2);
            over += usize::from(invalid);
            let expected = if invalid {
                Mode::Suppressed
            } else if recovery {
                Mode::Recovering
            } else {
                Mode::Active
            };
            assert_eq!(row.decision.mode, expected);
            recovery = invalid;
            assert_eq!(row.decision.causes, if invalid { BAD_FEEDBACK } else { 0 });
        }
        assert!(over > 0 && a.stops.iter().sum::<usize>() > 0);
        println!("over-capacity {over}");
        if angle == 20. {
            assert!(a.peak <= 0.05 && a.rms() <= 0.02);
        }
    }
}

fn faults(k: usize, i: &mut Input) {
    match k {
        10..=11 | 15..=18 => i.estimate = None,
        22..=23 | 26..=28 => i.feedback = None,
        32..=35 => i.estimate.as_mut().unwrap().sample = 31 * T,
        38 => i.estimate.as_mut().unwrap().valid = false,
        40 => i.feedback.as_mut().unwrap().valid = false,
        43 => i.estimate.as_mut().unwrap().value.body_rate.0[0] = f64::NAN,
        44 => i.estimate = None,
        47 => i.estimate.as_mut().unwrap().value.attitude = Quaternion([1.; 4]),
        50 => i.estimate.as_mut().unwrap().sample = i.now + 1,
        53 => i.feedback.as_mut().unwrap().arrival = i.now + 1,
        56 => i.feedback.as_mut().unwrap().sample = i.now - 2 * T,
        57 => i.feedback.as_mut().unwrap().sample = i.now - T,
        60..=62 => i.reference = None,
        65 => i.feedback.as_mut().unwrap().value[0] = 0.201,
        68 => {
            let r = &mut i.reference.as_mut().unwrap().value;
            let mut v = r.rate_inertial_rad_s.vector();
            v.0[0] = f64::INFINITY;
            r.rate_inertial_rad_s = RadPerSec::new(v);
        }
        71 => i.reference.as_mut().unwrap().sample -= 1,
        74 => i.feedback.as_mut().unwrap().value[1] = f64::NAN,
        _ => (),
    }
}

#[test]
fn faults_and_recovery() {
    let (a, tape) = trial(Scenario {
        noisy: true,
        inject: faults,
        ..Scenario::default()
    });
    assert!(a.peak <= 0.05 && a.rms() <= 0.02);
    for (k, row) in tape.iter().enumerate() {
        let cause = match k {
            17 | 18 | 34 | 35 => STALE_ESTIMATE,
            28 => STALE_FEEDBACK,
            38 | 43 | 44 | 47 => BAD_ESTIMATE,
            40 | 65 | 74 => BAD_FEEDBACK,
            50 | 53 => CLOCK,
            60..=62 | 68 | 71 => NO_REFERENCE,
            _ => 0,
        };
        let mode = match k {
            19 | 29 | 36 | 39 | 41 | 45 | 48 | 51 | 54 | 63 | 66 | 69 | 72 | 75 => Mode::Recovering,
            _ if cause != 0 => Mode::Suppressed,
            _ => Mode::Active,
        };
        let discard = match k {
            32..=35 => 1,
            56 => 2,
            _ => 0,
        };
        let d = row.decision;
        assert_eq!(
            (d.mode, d.causes, d.discarded),
            (mode, cause, discard),
            "tick {k}"
        );
    }
}

#[test]
fn ideal_and_refined_plant() {
    let model = support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let s = Scenario::default();
    let (ideal, rows) = trial(s);
    let (baseline, direct) = run::<true, true>(&cfg, s, 4);
    let (refined, _) = run::<false, true>(&cfg, s, 8);
    for (k, (a, b)) in rows.iter().zip(direct).enumerate() {
        assert_eq!(replay::fields(a), replay::fields(&b), "tick {k}");
        let bits = |(q, w, h): (Quaternion, Vector3, Wheels)| {
            (
                q.0.map(f64::to_bits),
                w.0.map(f64::to_bits),
                h.map(f64::to_bits),
            )
        };
        assert_eq!(bits(ideal.trajectory[k]), bits(baseline.trajectory[k]));
    }
    let flatten = |(q, w, h): (Quaternion, Vector3, Wheels)| q.0.into_iter().chain(w.0).chain(h);
    for (x, y) in flatten(ideal.endpoint).zip(flatten(refined.endpoint)) {
        assert!((x - y).abs() < 1e-12);
    }
}

#[test]
fn age_boundary_and_atomic_errors() {
    let model = support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let (_, rows) = trial(Scenario::default());
    let mut caller = Caller::default();
    let mut stage = [Staged::default(); N];
    let mut cmd = Command::default();
    caller
        .tick(&cfg, &rows[0].input, &mut cmd, &mut stage)
        .unwrap();
    for age in [2 * T, 2 * T + 1] {
        let mut input = rows[3].input;
        input.estimate.as_mut().unwrap().sample = input.now - age;
        let d = caller
            .clone()
            .tick(&cfg, &input, &mut cmd.clone(), &mut stage)
            .unwrap();
        assert_eq!(d.causes, if age == 2 * T { 0 } else { STALE_ESTIMATE });
    }
    let mut simultaneous = rows[1].input;
    simultaneous.estimate.as_mut().unwrap().value.attitude = Quaternion([0.; 4]);
    simultaneous.feedback.as_mut().unwrap().value[1] = f64::NAN;
    simultaneous.reference = None;
    let d = caller
        .clone()
        .tick(&cfg, &simultaneous, &mut cmd.clone(), &mut stage)
        .unwrap();
    assert_eq!(d.causes, BAD_ESTIMATE | BAD_FEEDBACK | NO_REFERENCE);
    let mut bad = rows[1].input;
    bad.estimate.as_mut().unwrap().value.body_rate = Vector3([f64::MAX; 3]);
    let before = format!("{caller:?} {cmd:?}");
    assert!(matches!(
        caller.tick(&cfg, &bad, &mut cmd, &mut stage),
        Err(TickError::Command)
    ));
    assert_eq!(before, format!("{caller:?} {cmd:?}"));
    let d = caller
        .tick(&cfg, &rows[1].input, &mut cmd, &mut stage)
        .unwrap();
    assert_eq!(d.discarded, 0);
}

#[test]
fn mixed_capture() {
    let (_, rows) = trial(Scenario {
        ticks: 80,
        partial: true,
        angle: 20.,
        inject: |k, i| {
            if k == 0 {
                i.estimate = None;
                i.feedback = None;
            } else {
                faults(k, i);
            }
        },
        ..Scenario::default()
    });
    assert!(rows
        .iter()
        .any(|r| r.command.clips.iter().any(|c| c.rating)));
    assert!(rows
        .iter()
        .any(|r| r.command.clips.iter().any(|c| c.momentum)));
    assert_eq!(
        rows[79].decision.observation.unwrap().status,
        Status::Commanded { hold_s: 0.5 }
    );
    assert_eq!(
        rows[80].decision.observation.unwrap().status,
        Status::Terminal
    );
    assert_eq!(rows[79].command.limited, rows[80].command.limited);
    if std::env::var_os("WRITE_CLOSED_LOOP").is_some() {
        use std::fmt::Write;
        let mut out = String::new();
        for row in replay::capture(&rows) {
            for (i, word) in row.into_iter().enumerate() {
                if i != 0 {
                    out.push(' ');
                }
                write!(out, "{word:x}").unwrap();
            }
            out.push('\n');
        }
        std::fs::write("tests/data/closed_loop.txt", out).unwrap();
    }
}

#[test]
fn isolated_invalid_deliveries() {
    type Injection = fn(usize, &mut Input);
    let cases: [(Injection, u16); 8] = [
        (
            |k, i| {
                if k == 38 {
                    faults(k, i)
                }
            },
            BAD_ESTIMATE,
        ),
        (
            |k, i| {
                if k == 40 {
                    faults(k, i)
                }
            },
            BAD_FEEDBACK,
        ),
        (
            |k, i| {
                if k == 43 {
                    faults(k, i)
                }
            },
            BAD_ESTIMATE,
        ),
        (
            |k, i| {
                if k == 47 {
                    faults(k, i)
                }
            },
            BAD_ESTIMATE,
        ),
        (
            |k, i| {
                if k == 50 {
                    faults(k, i)
                }
            },
            CLOCK,
        ),
        (
            |k, i| {
                if k == 53 {
                    faults(k, i)
                }
            },
            CLOCK,
        ),
        (
            |k, i| {
                if k == 65 {
                    faults(k, i)
                }
            },
            BAD_FEEDBACK,
        ),
        (
            |k, i| {
                if k == 68 {
                    faults(k, i)
                }
            },
            NO_REFERENCE,
        ),
    ];
    for (inject, cause) in cases {
        let (score, rows) = trial(Scenario {
            inject,
            ..Scenario::default()
        });
        assert!(score.peak <= 0.05 && score.rms() <= 0.02);
        let suppressed: Vec<_> = rows
            .iter()
            .filter(|r| r.decision.mode == Mode::Suppressed)
            .collect();
        assert_eq!(suppressed.len(), 1);
        assert_eq!(suppressed[0].decision.causes, cause);
    }
}

fn gap<const END: usize>(k: usize, input: &mut Input) {
    if (180..END).contains(&k) {
        input.estimate = None;
    }
}

#[test]
fn settled_outage() {
    for (end, noisy) in [(186, true), (190, true), (190, false)] {
        let (score, tape) = trial(Scenario {
            noisy,
            inject: if end == 186 { gap::<186> } else { gap::<190> },
            ..Scenario::default()
        });
        for (k, row) in tape.iter().enumerate() {
            let expected = if (182..end).contains(&k) {
                (Mode::Suppressed, STALE_ESTIMATE)
            } else if k == end {
                (Mode::Recovering, 0)
            } else {
                (Mode::Active, 0)
            };
            assert_eq!(
                (row.decision.mode, row.decision.causes),
                expected,
                "tick {k}"
            );
        }
        // Include the state at resumption before the new torque takes effect.
        let resume = end + 1 - 120;
        let peak = |values: &[f64]| values.iter().copied().fold(0., f64::max);
        let before = peak(&score.errors[..180 - 120]);
        let coast = peak(&score.errors[182 - 120..=resume]);
        let recovery = score.errors[resume..].iter().position(|&x| x <= before);
        println!("pre-gap peak {before:.8} coast peak {coast:.8} return after {recovery:?} s");
        if !noisy {
            // Compare coast drift with a constant excess rate along the slew axis.
            let [x, y, z] = score.trajectory[182].1 .0;
            let excess = (2. * x - y + 2. * z) / 3. - 1e-3;
            println!(
                "clean coast entry {:.8} deg, excess {excess:.8} rad/s, linear drift {:.8} deg",
                score.errors[182 - 120],
                (9. * excess).to_degrees()
            );
        }
        if noisy {
            // The ten-second negative control loses continuous pointing.
            assert_eq!(score.peak <= 0.05, end == 186);
            assert!(score.rms() <= 0.02);
            assert!(recovery.is_some_and(|seconds| seconds <= 120));
        }
    }
}
