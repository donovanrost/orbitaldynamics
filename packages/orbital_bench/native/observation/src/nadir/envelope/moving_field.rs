//! Force-study inputs are used here for synthesis and evaluation only.
use super::*;
use moving::FieldWalk;
use nav::gravity::Field;
use orbital_foundation_rotation::Quaternion;
use orbital_foundation_rotation::Vector3;

const COEFFICIENT_BYTES: usize = 16 * (TERMS + 1);
const ORIENTATION_BYTES: usize = 8 + 9 * 8;
const ARC_BYTES: usize = ORIENTATION_BYTES + 7 * 48;
const PACK: &[u8] = include_bytes!("../../../fixtures/field.bin");
const WHITE: Cell = Cell {
    p: 5,
    v: 5,
    f: 0,
    t: 0,
    drop: 0,
};
const CORRELATED: Cell = Cell {
    f: 9,
    t: 900,
    ..WHITE
};
struct ScenarioData<'a> {
    index: usize,
    epoch: i64,
    field: Field<'a>,
    minutes: [State; 7],
}
impl<'a> ScenarioData<'a> {
    fn new(index: usize, terms: &'a mut [Term], fault: bool) -> Self {
        let mut r = &PACK[COEFFICIENT_BYTES + ARC_BYTES * index..];
        let epoch = i64::from_le_bytes(tape::take(&mut r).unwrap());
        let axes = from_fn(|_| tape::floats(&mut r).unwrap());
        let minutes = from_fn(|_| tape::floats(&mut r).unwrap());
        let mut c = PACK;
        let [gm, radius] = tape::floats(&mut c).unwrap();
        let pairs: [[f64; 2]; TERMS] = from_fn(|_| tape::floats(&mut c).unwrap());
        let field = Field::prepare::<Host>(
            16,
            16,
            if fault { gm * 1.001 } else { gm },
            radius,
            epoch,
            axes,
            &pairs,
            terms,
        )
        .unwrap();
        Self {
            index,
            epoch,
            field,
            minutes,
        }
    }
    fn draws(&self, c: Cell, seed: u64, n: usize) -> Vec<Option<State>> {
        c.sample(seed, |k| self.minutes[k], n)
    }
    fn walk(&self, c: Cell, first: State, case: Case) -> FieldWalk<'_, Host> {
        FieldWalk::field(
            self.epoch,
            first,
            Model::new(c, "G").gm.unwrap(),
            &self.field,
            case,
        )
        .unwrap()
    }
}

// Geometry only. Use a noisy prior, restart the geometric prediction each minute,
// and check the whole planned path without consulting a future measurement.
#[test]
fn fixed_cone() {
    for i in 0..4 {
        let mut terms = [Term::default(); TERMS];
        let data = ScenarioData::new(i, &mut terms, false);
        let sim = data.walk(WHITE, data.draws(WHITE, 0, 1)[0].unwrap(), Case::Late);
        let mut n = nav::Navigator::<Host>::candidate(Cache::new(&data.field), true);
        let mut prior = sim.navigator().estimate().unwrap().orbit;
        let mut min = 2_f64;
        for k in 0..=END {
            if k % 60 == 0 {
                if k > 0 {
                    prior.tag += MINUTE;
                    prior.last_accepted = prior.tag;
                    let q = n.kinematics(prior.tag).unwrap();
                    prior.state[..3].copy_from_slice(&q.r);
                    prior.state[3..].copy_from_slice(&q.v);
                }
                n.initialize(&prior).unwrap();
            }
            let r = sim.plan().reference(&n, k as u64 * SECOND).unwrap();
            min = min.min(difference(
                rotate(r.attitude.0, [0., 0., 1.]),
                sim.plan().cone().0,
            ));
        }
        assert!(
            min > 2. * 5_f64.to_radians().sin(),
            "arc {i} min chord {min}"
        );
    }
}

use super::super::score::Flow;
use shadow::Outcome;
const CASES: [Case; 16] = [
    Case::Late,
    Case::Late,
    Case::Late,
    Case::Late,
    Case::Late,
    Case::MissingAtJoin,
    Case::Late,
    Case::MissingFirst,
    Case::RejectedSecond,
    Case::EarlyGate,
    Case::LateOutage,
    Case::Acquisition,
    Case::Correction,
    Case::Pose,
    Case::Rate,
    Case::Cone,
];
// Recording positions 0–4 select nominal arcs, 5–15 exercise plan
// challenges, and the final recording perturbs GM before construction.
const GAP: usize = 6;
const DOMAIN: usize = 16;
const fn case(id: usize) -> Case {
    if id == DOMAIN { Case::Late } else { CASES[id] }
}
fn omitted(id: usize) -> u8 {
    if id == GAP {
        return 1 << 4;
    }
    (0..6).fold(0, |mask, i| {
        mask | ((!case(id).receives((i + 1) * 60) as u8) << i)
    })
}

impl ScenarioData<'_> {
    fn header(&self, c: Cell, id: usize, z: &[Option<State>]) -> Vec<u8> {
        let mut bytes = Vec::with_capacity(120000);
        bytes.extend(FIELD);
        bytes.extend([case(id) as u8, omitted(id)]);
        let at = COEFFICIENT_BYTES + self.index * ARC_BYTES;
        bytes.extend(&PACK[at..at + ORIENTATION_BYTES]);
        let gm = f64::from_le_bytes(PACK[..8].try_into().unwrap());
        doubles(&mut bytes, [if id == DOMAIN { gm * 1.001 } else { gm }]);
        bytes.extend(&PACK[8..COEFFICIENT_BYTES]);
        let g = Model::new(c, "G").gm.unwrap();
        doubles(
            &mut bytes,
            g.white.into_iter().chain(g.stationary).chain([g.rho]),
        );
        bytes.extend(HEADER);
        bytes.extend(SECOND.to_le_bytes());
        for _ in 0..3 {
            bytes.extend(self.epoch.to_le_bytes())
        }
        doubles(&mut bytes, z[0].unwrap().into_iter().chain([0.; 21]));
        for (i, x) in z.iter().enumerate().skip(1) {
            bytes.extend((self.epoch + i as i64 * MINUTE).to_le_bytes());
            doubles(&mut bytes, x.unwrap());
        }
        bytes.extend(&PLAN[8..]);
        bytes.push(Precision::Like as u8);
        bytes
    }
}

#[derive(Default, Debug)]
struct Block {
    score: Score,
    acquisition: Score,
    jumps: V,
    permissive: usize,
    joins: [usize; 4],
}
fn same(a: Result<Reference, Refusal>, b: Result<Reference, Refusal>) {
    let bits = |r: Reference| {
        (
            r.attitude.0.map(f64::to_bits),
            r.rate_inertial_rad_s.vector().0.map(f64::to_bits),
            r.acceleration_inertial_rad_s2.vector().0.map(f64::to_bits),
        )
    };
    assert_eq!(a.map(bits), b.map(bits))
}
fn closed(
    data: &ScenarioData,
    c: Cell,
    seed: u64,
    id: usize,
    truth: &[Truth],
    block: &mut Block,
    record: bool,
) -> (Vec<u8>, Vec<u8>) {
    let mut z = data.draws(c, seed, 7);
    let case = case(id);
    if case == Case::RejectedSecond {
        z[2].as_mut().unwrap()[0] += 1.
    }
    let mut input = if record {
        data.header(c, id, &z)
    } else {
        vec![]
    };
    let mut output = vec![];
    for i in 0..6 {
        if omitted(id) & (1 << i) != 0 {
            z[i + 1] = None
        }
    }
    let first = z[0].unwrap();
    let mut sim = data.walk(c, first, case);
    let mut p = Plant {
        q: Quaternion(sim.plan().initial_pose()),
        rate: Vector3::ZERO,
        h: [0.; 4],
    };
    let mut rng = Random(seed + 10000);
    let mut refused = None;
    let mut accepted_before = 0;
    let mut previous = None;
    let mut window: Option<Window> = None;
    let mut settled = 180;
    let mut execute = false;
    let mut safe = true;
    let score = &mut block.score;
    let mut minimum = f64::INFINITY;
    for k in 0..=END {
        let now = k as u64 * SECOND;
        let gps = data.epoch + now as i64;
        let t = stand_in(k, &p, &mut rng);
        if record {
            let start = input.len();
            store(&mut input, &t);
            assert_eq!(input.len() - start, 309)
        }
        let mut frame = assessment(k);
        let join = k > 0 && k % 60 == 0;
        let fix = if join { z[k / 60].as_ref() } else { None };
        if record && k == 180 && matches!(id, 0..=8 | 10) {
            let fast = data
                .walk(c, first, case)
                .acquisition_prediction([z[1].as_ref(), z[2].as_ref()]);
            same(fast, sim.left_acquisition());
        }
        let last = sim.navigator().estimate().unwrap().orbit.last_accepted;
        let left = if join && k >= 180 && refused.is_none() {
            let n = sim.navigator();
            let q = n.kinematics(gps).unwrap();
            Some((q, sim.plan().reference(n, now)))
        } else {
            None
        };
        let s = sim.step(&t, fix, frame.as_mut()).unwrap();
        if record {
            moving_row(&mut output, &s)
        }
        let n = sim.navigator();
        let committed = n.estimate().unwrap();
        if join {
            let status = s.output.navigation.unwrap().0.status;
            accepted_before += usize::from(k < 180 && status == Status::Accepted);
            score.gated_fixes += usize::from(status == Status::InnovationGate);
            if k >= 180 && status == Status::Accepted {
                block.joins[k / 60 - 3] += 1
            }
            if case == Case::RejectedSecond && k == 120 {
                assert_eq!(status, Status::InnovationGate)
            }
            if case == Case::LateOutage && k == 300 {
                assert!(n.kinematics(gps).is_ok());
                assert_eq!(n.kinematics(gps + 1).unwrap_err(), nav::Unusable::Expired);
            }
            if (case == Case::LateOutage || id == DOMAIN) && k == 360 {
                assert_eq!(status, Status::Expired)
            }
            if case == Case::Correction && k == 360 {
                assert_eq!(status, Status::Accepted)
            }
            if (case == Case::MissingAtJoin && k == 180) || (id == GAP && k == 300) {
                assert_eq!(status, Status::Missing)
            }
        }
        let u = s.output.command.limited;
        let (cone, radius) = sim.plan().cone();
        let clear = score.physical(&p, t.estimate, s.output.command, (cone, radius)) - 1. / MICRO;
        minimum = minimum.min(clear);
        if k >= 360 {
            safe &= clear > 0.
        }
        if let Some((_, d)) = s.output.assessment {
            if k == 300 {
                assert_eq!(d.outcome, Outcome::Defer)
            }
            if k == 360 {
                execute = d.outcome == Outcome::Execute;
                if case == Case::LateOutage || id == DOMAIN {
                    assert_eq!(d.outcome, Outcome::Inhibit)
                }
            }
            if s.reference.is_err() || (case == Case::Cone && k == 360) {
                assert!(s.evidence.is_none() && d.unknown & 4 != 0 && !execute);
            } else {
                let [e, v, g] = s.evidence.unwrap();
                assert_eq!(d.margins[..3], [19000, 19_000_000, 50]);
                assert_eq!(d.margins[3], 45000 - i128::from(e + 50 + 10 * v + 50 * g));
                window = Some(Window {
                    start: k,
                    terms: [(e + 50) as f64, v as f64, g as f64],
                });
                if execute {
                    safe &= k == 360
                        && d.unknown == 0
                        && d.margins[3] > 0
                        && n.tag().covers(Gps(gps + 10 * SECOND as i64))
                }
            }
        }
        if case == Case::Cone && k == 360 {
            let separation = |ns: u64| {
                let q = n.kinematics(data.epoch + ns as i64).unwrap();
                difference(scale(q.r, -1. / norm(q.r)), cone)
            };
            assert!((360..=370).all(|j| separation(j * SECOND) > radius));
            assert!(separation(365 * SECOND + SECOND / 2) < radius);
        }
        match s.reference {
            Err(reason) => {
                assert_eq!(u, [0.; 4]);
                assert_eq!(s.output.mode, Mode::Suppressed);
                assert_eq!(refused.get_or_insert((k, reason)).1, reason);
            }
            Ok(r) => {
                assert!(refused.is_none());
                assert_eq!(
                    s.output.mode,
                    if k == END {
                        Mode::Terminal
                    } else {
                        Mode::Active
                    }
                );
                if k >= 120 {
                    let tracking = angle(p.q.0, r.attitude.0) * MICRO;
                    let i = usize::from(k >= 180);
                    score.peak[i] = score.peak[i].max(tracking);
                    if k >= 180 && tracking >= 45000. {
                        settled = k + 1
                    }
                }
                if k >= 180 {
                    let q = n.kinematics(gps).unwrap();
                    if let Some((l, row)) = left {
                        let row = row.unwrap();
                        let jumps = [
                            angle(row.attitude.0, r.attitude.0),
                            difference(
                                row.rate_inertial_rad_s.vector().0,
                                r.rate_inertial_rad_s.vector().0,
                            ),
                            difference(
                                row.acceleration_inertial_rad_s2.vector().0,
                                r.acceleration_inertial_rad_s2.vector().0,
                            ),
                        ]
                        .map(|v| v * MICRO);
                        for (m, d) in block.jumps.iter_mut().zip(jumps) {
                            *m = m.max(d)
                        }
                        if fix.is_none() || committed.outcome.status == Status::InnovationGate {
                            assert_eq!(
                                [l.r, l.v].map(|x| x.map(f64::to_bits)),
                                [q.r, q.v].map(|x| x.map(f64::to_bits))
                            );
                            assert!(jumps[1] <= 0.01 && jumps[2] <= 0.001);
                        }
                        if let Some(ideal) = truth.get(k) {
                            let group = if k == 180 {
                                &mut block.acquisition
                            } else {
                                &mut *score
                            };
                            group.reference(seed, k, (gps - last) / SECOND as i64, 1, row, ideal);
                        }
                    }
                    if let Some(ideal) = truth.get(k) {
                        score.reference(
                            seed,
                            k,
                            (gps - committed.orbit.last_accepted) / SECOND as i64,
                            0,
                            r,
                            ideal,
                        );
                        score.true_accel = score.true_accel.max(norm(ideal.accel) * MICRO);
                        score.supplied_accel = score
                            .supplied_accel
                            .max(norm(r.acceleration_inertial_rad_s2.vector().0) * MICRO);
                        assert!(score.true_accel.max(score.supplied_accel) < 10.);
                        let flow = Flow {
                            cache: *n.perturbation(),
                            elapsed: (gps - committed.orbit.tag) as f64 / 1e9,
                        };
                        if let Some((start, prev)) = previous {
                            score.reset_flow(start, left.map_or(r, |x| x.1.unwrap()), prev)
                        }
                        previous = Some(([q.r, q.v], flow));
                        if let Some(w) = window.filter(|w| k <= w.start + 10) {
                            let ok = w.enclose(score, k, p, u, ([q.r, q.v], flow), ideal);
                            score.unresolved += usize::from(!ok);
                            if k >= 360 {
                                safe &= ok
                            }
                        }
                    }
                }
            }
        }
        if k < END {
            p.advance(&Array, u, 1., 8, f64::sqrt, |_, _, _| {});
        }
    }
    let expected = match case {
        Case::Late if id == DOMAIN => Some((0, Refusal::Domain)),
        Case::Late | Case::MissingAtJoin => {
            (accepted_before < 2).then_some((180, Refusal::Unconverged))
        }
        Case::MissingFirst | Case::RejectedSecond | Case::LateOutage => {
            Some((180, Refusal::Unconverged))
        }
        Case::EarlyGate => Some((120, Refusal::Unconverged)),
        Case::Acquisition => Some((180, Refusal::Clearance)),
        Case::Correction => Some((360, Refusal::Clearance)),
        Case::Pose | Case::Rate => Some((180, Refusal::Join)),
        Case::Cone => Some((365, Refusal::Clearance)),
        _ => unreachable!(),
    };
    assert_eq!(refused, expected);
    score.minimum_chord_margin =
        Some(minimum.min(score.minimum_chord_margin.unwrap_or(f64::INFINITY)));
    score.eligible += 1;
    score.execute += usize::from(execute);
    score.refused += usize::from(refused.is_some());
    block.permissive += usize::from(execute && !safe);
    if refused.is_none() {
        score.settled = score.settled.max(settled)
    }
    if record {
        assert_eq!(execute, id <= 6);
        let replay = moving_replay(&input).unwrap();
        assert!(
            replay == output,
            "first divergence {:?}",
            replay.iter().zip(&output).position(|(x, y)| x != y)
        );
    }
    (input, output)
}

pub(crate) fn representatives(dir: Option<&str>, arcs: &[Vec<Truth>]) {
    for id in 0..=DOMAIN {
        let mut terms = [Term::default(); TERMS];
        let index = match id {
            0..=3 => id,
            4 => 1,
            _ => 0,
        };
        let data = ScenarioData::new(index, &mut terms, id == DOMAIN);
        let mut block = Block::default();
        let truth = arcs.get(index).map_or(&[][..], Vec::as_slice);
        let (input, output) = closed(
            &data,
            if id == 4 { CORRELATED } else { WHITE },
            0,
            id,
            truth,
            &mut block,
            true,
        );
        if !truth.is_empty() {
            assert!(block.hard());
            println!("challenge {id} {block:?}");
        }
        if let Some(dir) = dir {
            fs::write(format!("{dir}/nadir-{}.in", id + 13), input).unwrap();
            fs::write(format!("{dir}/nadir-{}.out", id + 13), output).unwrap();
        }
    }
}

#[test]
fn representative_walks() {
    representatives(None, &[])
}

mod grid;
pub(crate) use grid::run;

#[test]
fn malformed_field_records() {
    let mut terms = [Term::default(); TERMS];
    let data = ScenarioData::new(0, &mut terms, false);
    let (input, _) = closed(&data, WHITE, 0, 0, &[], &mut Block::default(), true);
    let body = FIELD.len() + 2 + ORIENTATION_BYTES + COEFFICIENT_BYTES + 40 + HEADER.len() + 8;
    for i in [
        3,
        4,
        5,
        6,
        7,
        8,
        9,
        body,
        body + 8,
        body + 16,
        body + 24 + 48 + 168,
    ] {
        let mut bad = input.clone();
        bad[i] ^= 128;
        assert!(moving_replay(&bad).is_err(), "offset {i}");
    }
    for offset in [17, 17 + 72, 17 + 80, 17 + 88, 17 + 72 + COEFFICIENT_BYTES] {
        let mut bad = input.clone();
        bad[offset..offset + 8].copy_from_slice(&f64::NAN.to_le_bytes());
        assert!(moving_replay(&bad).is_err());
    }
    let grant = body + 24 + 48 + 168 + 6 * 56 + shadow::SIZE;
    for field in [shadow::layout::HI, shadow::layout::DURATION] {
        let mut bad = input.clone();
        bad[grant + field..grant + field + 8].copy_from_slice(&u64::MAX.to_le_bytes());
        assert!(moving_replay(&bad).is_err());
    }
    let mut bad = input;
    bad[9..17].copy_from_slice(&i64::MAX.to_le_bytes());
    assert!(moving_replay(&bad).is_err());
    assert!(moving_replay(&bad[..128]).is_err());
}

/// Re-time the same assessment input with process counters around the step.
#[cfg(feature = "recording-latency")]
pub(crate) fn latency() {
    let input = fs::read(std::env::args().nth(2).expect("field tape")).unwrap();
    let mut terms = [Term::default(); TERMS];
    let g = FieldTape::decode(&input, &mut terms).unwrap();
    for i in 0..896 {
        let mut walk = g.start().unwrap();
        for k in 0..360 {
            walk.step(&g.tape.ticks[k], g.measurement(k), None).unwrap();
        }
        let mut frame = g.tape.frames[1];
        let (s, counters) = crate::measurement::measure(|| {
            walk.step(&g.tape.ticks[360], g.measurement(360), Some(&mut frame))
                .unwrap()
        });
        assert!(s.evidence.is_some());
        counters.report("warm", "field", i);
    }
}
pub(crate) mod disturbed;
