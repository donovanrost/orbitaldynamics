//! Host simulation only. See README for the fixed profile and exclusions.
use orbital_attitude_control::{self as control, estimator::Message};
use orbital_attitude_simulation::{self as sim, Error};
use orbital_estimation_navigation as nav;
use orbital_foundation_estimate_tag as tag;
use orbital_foundation_rotation::{Quaternion as Q, Vector3 as V};
use orbital_resources_shadow_observation as shadow;
use recording::Recording;
use sensors::Delivery;
use trace::Trace;
mod advisory;
mod evaluate;
mod evidence;
mod observer;
mod policy;
mod recording;
mod review;
mod scenario;
mod sensors;
use scenario::{Case, Scenario};
mod trace;
const T: u64 = 1_000_000_000;
const TIME: Error = Error::InvalidInput("chronology");

struct Run {
    gate: advisory::Gate,
    trace: Trace,
    truth: Vec<evaluate::State>,
    packets: Vec<Delivery>,
    summary: sim::Summary,
}
fn simulate(
    record: &Recording,
    scenario: Scenario,
    replay: Option<&[Delivery]>,
    duration: u64,
) -> Result<Run, Error> {
    let case = scenario.physical;
    let x = V([1., 0., 0.]);
    let y = V([0., 1., 0.]);
    let z = V([0., 0., 1.]);
    let wheels = [x, y, z, z].map(|axis_body| sim::Wheel {
        axis_body,
        capacity_nms: 0.2,
        rated_nm: 0.02,
        rotor_kg_m2: 0.,
        curve: &[],
    });
    let model = sim::Model {
        vehicle: sim::Vehicle {
            inertia_kg_m2: [[5., 0., 0.], [0., 5., 0.], [0., 0., 5.]],
            wheels: &wheels,
        },
        allocation: sim::Allocation {
            rows_body: &[x, y, z.scale(0.5), z.scale(0.5)],
        },
    };
    let config = control::Config::new(
        control::Spec {
            vehicle: model.vehicle,
            allocation: model.allocation,
            period_s: 1.,
            gains: Some(sim::Gains {
                omega_n: 0.1,
                zeta: 0.8,
            }),
        },
        control::Capacity {
            wheels: 4,
            curve_points: 0,
        },
    )
    .map_err(Error::Configuration)?;
    let n = duration.div_ceil(T) as usize + 1;
    let hidden = case == Case::Hidden;
    let rows = [recording::REFERENCE; 372];
    let arc: sim::Run = sim::Run {
        initial: sim::Initial {
            attitude: sensors::small(0.04),
            body_rate_rad_s: if hidden { V([0., 0., 0.001]) } else { V::ZERO },
            wheel_momentum_nms: if hidden {
                &[0., 0., 0.01, 0.01]
            } else {
                &[0.; 4]
            },
        },
        duration_s: duration as f64 / 1e9,
        epoch_s: 0.,
        step_s: 1.,
        diagnostics: true,
        orbit: None,
        solver: Default::default(),
        mode: sim::Mode::Measured {
            tick_ns: T,
            wheel_max_age_ns: 2 * T,
            references: Some(&rows[..n]),
            settle_s: 0.,
        },
    };
    let mut packets = Vec::with_capacity(n);
    let mut trace = Trace::new();
    let mut truth = Vec::with_capacity(n);
    let sensors = sensors::Instruments {
        replay,
        case,
        log: &mut packets,
        seed: 73,
        mid: None,
    };
    let observer = if case == Case::Off {
        None
    } else {
        Some(observer::Observer::new(
            record.epoch,
            &record.prior,
            &record.fixes,
            &record.plans,
        )?)
    };
    let mut gate = advisory::Gate::new(scenario.history);
    let policy = policy::Policy {
        gate: &mut gate,
        attestation: evidence::Policy::fixed(record.epoch),
        // Independent GPS origin of the instrument tape, never inferred from a plan.
        inputs: [300 * T, 360 * T].map(|now| {
            evidence::Evidence::read(
                tag::ScenarioEpoch(tag::Gps(820_929_618_000_000_000)),
                now,
                if now == 300 * T {
                    ["ok"; 2]
                } else {
                    scenario.inputs
                },
            )
        }),
        config,
        observer,
        trace: &mut trace,
        started: false,
        remaining: 0,
        duration,
    };
    let outcome = arc.prepare(&model, &sim::NoLoad)?.simulate_measured(
        sensors,
        sensors::StandIn,
        policy,
        |node| {
            truth.push(evaluate::State::capture(node));
            Ok(())
        },
    )?;
    assert_eq!((truth.len(), packets.len(), trace.offsets.len()), (n, n, n));
    Ok(Run {
        gate,
        trace,
        truth,
        packets,
        summary: outcome.summary,
    })
}
const RECORDED: [Case; 9] = [
    Case::Nominal,
    Case::Exact,
    Case::Lapse,
    Case::Expired,
    Case::Stale,
    Case::Fix,
    Case::Rate,
    Case::Before,
    Case::Overflow,
];
const SIMULATED: [Case; 8] = [
    Case::Sim,
    Case::Exact,
    Case::Lapse,
    Case::Expired,
    Case::Stale,
    Case::Faults,
    Case::Outage,
    Case::Partial,
];
fn run(case: Case, recorded: bool) -> Result<Run, Error> {
    let mut r = Recording::read();
    r.edit(case);
    let duration = 370 * T + if case == Case::Partial { T / 2 } else { 0 };
    let run = simulate(
        &r,
        Scenario::clean(case),
        recorded.then_some(&r.packets),
        duration,
    )?;
    if SIMULATED.contains(&case) || RECORDED[..6].contains(&case) {
        review::check(&run.trace, case);
    }
    Ok(run)
}

fn projected(case: Case) -> Vec<u8> {
    match run(case, true) {
        Ok(r) => {
            r.trace.compare(case, false);
            if case != Case::Rate {
                r.score(case)
            } else {
                eprintln!(
                    "rate: isolation only, final angle {}",
                    r.truth.last().unwrap().angle
                );
            }
            r.trace.bytes
        }
        Err(e) => {
            let id = match e {
                Error::InvalidInput("epoch range") => 1,
                Error::InvalidInput("GPS overflow") => 2,
                TIME => 3,
                _ => panic!("{e}"),
            };
            assert_eq!(
                id,
                match case {
                    Case::Before => 1,
                    Case::Overflow => 2,
                    Case::Future | Case::Arrival | Case::Swapped | Case::OffGrid => 3,
                    _ => panic!("{case:?}: {e}"),
                }
            );
            [b"ERR\x04".as_slice(), &[id]].concat()
        }
    }
}
fn check_faults(r: &Run) {
    use policy::Mode::*;
    for k in 0..=370 {
        let row = r.trace.row(k);
        let mode = match k {
            0 | 9 | 14 | 16 | 24 => Suppressed,
            10 | 15 | 17 | 25 => Recovering,
            11 | 21 | 23 => Invalid,
            370 => Terminal,
            _ => Active,
        };
        let cause = match k {
            0 => 1,
            9 => 2,
            14 | 23 => 4,
            16 | 24 => 8,
            _ => 0,
        };
        let remaining = match k {
            9 | 14 | 16 | 23 | 24 => 2,
            10 | 11 | 15 | 17 | 25 => 1,
            _ => 0,
        };
        assert_eq!(
            [row[0], row[117], row[118], row[119]],
            [
                mode as u8,
                cause,
                matches!(k, 16 | 19 | 24) as u8,
                remaining
            ],
            "fault schedule at {k}"
        );
    }
    assert_eq!(recording::word(r.trace.row(5), 129), 2 * T);
    assert_eq!(recording::word(r.trace.row(9), 129), 2 * T + 1);
}
fn same_motion(a: &Run, b: &Run) {
    assert_eq!(a.truth.len(), b.truth.len());
    for (x, y) in a.truth.iter().zip(&b.truth) {
        assert_eq!(x.bits(), y.bits())
    }
    assert_eq!(format!("{:?}", a.summary), format!("{:?}", b.summary));
}
fn integrated(scenario: Scenario) -> Run {
    let mut r = Recording::read();
    r.edit(scenario.physical);
    let duration = 370 * T
        + if scenario.physical == Case::Partial {
            T / 2
        } else {
            0
        };
    simulate(&r, scenario, None, duration).unwrap()
}

fn main() {
    use std::io::Write;
    let args: Vec<_> = std::env::args().skip(1).collect();
    if let [action, case] = args.as_slice() {
        if matches!(action.as_str(), "--audit" | "--replay") {
            let Some((id, scenario)) = Scenario::catalogue().find(|(id, _)| id == case) else {
                std::process::exit(2)
            };
            let r = integrated(scenario);
            let bytes = if action == "--audit" {
                let mut b = r.emit();
                r.gate.audit(&mut b);
                b
            } else {
                if id == "false" {
                    std::process::exit(2)
                }
                r.gate.replay().unwrap_or_else(|| std::process::exit(2))
            };
            std::io::stdout().write_all(&bytes).unwrap();
            return;
        }
        let case = Case::parse(case);
        let bytes = match action.as_str() {
            "--project" if RECORDED.contains(&case) => projected(case),
            "--emit" if SIMULATED.contains(&case) => run(case, false).unwrap().emit(),
            "--emit-recorded" if RECORDED[..6].contains(&case) => run(case, true).unwrap().emit(),
            _ => panic!("unsupported case"),
        };
        std::io::stdout().write_all(&bytes).unwrap();
        return;
    }
    assert!(args.is_empty());
    println!("Expected OBS v4 fixtures:\n{}", include_str!("SHA256SUMS"));
    for case in RECORDED {
        let bytes = projected(case);
        assert_eq!(
            bytes.len(),
            if matches!(case, Case::Before | Case::Overflow) {
                5
            } else {
                371 * 137 + 7 * 284 + 2 * 419
            }
        );
    }
    for case in [Case::Future, Case::Arrival, Case::Swapped, Case::OffGrid] {
        assert_eq!(projected(case), b"ERR\x04\x03");
    }
    let s = run(Case::Sim, false).unwrap();
    let r = Recording::read();
    assert_eq!(s.packets[0].bits(), r.packets[0].bits());
    s.trace.compare(Case::Sim, true);
    s.score(Case::Sim);
    for &case in &SIMULATED[1..] {
        let variant = run(case, false).unwrap();
        variant.score(case);
        match case {
            Case::Faults => check_faults(&variant),
            Case::Stale => assert_eq!(variant.trace.row(360)[0], 2),
            Case::Exact | Case::Lapse | Case::Expired => same_motion(&s, &variant),
            Case::Outage => assert_eq!(variant.trace.row(360), s.trace.row(360)),
            _ => (),
        }
    }
    evidence::check_policy(s.trace.assessments[1].frame, r.epoch);
    advisory::schedule_checks(s.trace.assessments[0].frame, s.trace.assessments[1].frame);
    let mut expected = include_str!("expected.txt").lines().skip(1);
    for (id, scenario) in Scenario::catalogue() {
        let (key, events) = expected.next().unwrap().split_once(' ').unwrap();
        assert_eq!(key, id);
        let r = integrated(scenario);
        if scenario.physical == Case::Sim {
            same_motion(&s, &r);
        }
        r.gate.check(id, events);
        println!("{id} {events}");
    }
    assert!(expected.next().is_none());
    review::regression(
        &run(Case::Lapse, false).unwrap().trace.assessments[1].frame,
        &run(Case::Exact, false).unwrap().trace.assessments[1].frame,
    );
    same_motion(&s, &run(Case::Off, false).unwrap());
    let other = simulate(&r, Scenario::clean(Case::Hidden), Some(&s.packets), 370 * T).unwrap();
    for (a, b) in s.packets.iter().zip(&other.packets) {
        assert_eq!(a.bits(), b.bits());
    }
    assert_eq!(s.trace.bytes, other.trace.bytes);
    assert_eq!(s.gate.replay(), other.gate.replay());
    for (a, b) in s.trace.assessments.iter().zip(&other.trace.assessments) {
        assert_eq!(a.frame, b.frame);
    }
    assert_ne!(s.truth.last(), other.truth.last());
    println!(
        "Hidden-state isolation only. Final angles {} and {} rad.",
        s.truth.last().unwrap().angle,
        other.truth.last().unwrap().angle
    );
}
