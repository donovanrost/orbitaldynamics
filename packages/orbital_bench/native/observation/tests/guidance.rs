//! Bounded host study only. See dev/guidance.md for the registered comparisons.
use orbital_foundation_rotation::{Quaternion, RadPerSec, RadPerSec2, Reference, Vector3};
#[path = "guidance/evaluator.rs"]
mod evaluator;
#[path = "guidance/fixture.rs"]
mod fixture;
#[path = "guidance/oracle.rs"]
mod oracle;
#[path = "guidance/policy.rs"]
mod policy;
use control::TickError;
use evaluator::*;
use fixture::*;
use oracle::*;
use tag::Scenario;

#[derive(Debug, Default)]
struct Errors([f64; 3]);
impl Errors {
    #[track_caller]
    fn check(&mut self, r: Reference, expected: Reference, limits: [f64; 3], t: f64) {
        let errors = [
            angle(r.attitude.0, expected.attitude.0),
            difference(
                r.rate_inertial_rad_s.vector().0,
                expected.rate_inertial_rad_s.vector().0,
            ),
            difference(
                r.acceleration_inertial_rad_s2.vector().0,
                expected.acceleration_inertial_rad_s2.vector().0,
            ),
        ];
        for i in 0..3 {
            assert!(
                errors[i] <= limits[i],
                "t={t}, errors {errors:?}, limits {limits:?}"
            );
            self.0[i] = self.0[i].max(errors[i]);
        }
    }
    fn ground(&mut self, r: Reference, g: Reference, n: f64, t: f64) {
        self.check(
            r,
            g,
            [
                1e-11,
                1e-12 * n.max(norm(g.rate_inertial_rad_s.vector().0)),
                1e-15f64
                    .max(1e-12 * n * n + 1e-9 * norm(g.acceleration_inertial_rad_s2.vector().0)),
            ],
            t,
        )
    }
    fn slew(&mut self, r: Reference, s: Reference, t: f64) {
        self.check(
            r,
            s,
            [
                1e-11,
                1e-13,
                1e-15 + 1e-12 * norm(s.acceleration_inertial_rad_s2.vector().0),
            ],
            t,
        )
    }
}

fn bits(sample: Sample) -> (Scenario, Segment, Result<[u64; 10], Invalid>) {
    (
        sample.time,
        sample.segment,
        sample.row.map(|r| {
            let [a, b, c, d] = r.attitude.0;
            let [x, y, z] = r.rate_inertial_rad_s.vector().0;
            let [u, v, w] = r.acceleration_inertial_rad_s2.vector().0;
            [a, b, c, d, x, y, z, u, v, w].map(f64::to_bits)
        }),
    )
}

#[test]
fn ground_geometry_limits_and_replay() {
    for case in cases() {
        let table = case.table();
        let h = case.header;
        let [first, from, to, last] = h.times;
        let [mu, a, ..] = case.elements;
        let n = (mu / a.powi(3)).sqrt();
        let orbit = |t| kepler(case.elements, h.mount, t);
        let slew = Slew {
            hold: h.hold,
            moving: (to < last).then(|| orbit(55.)),
        };
        let mut flipped = h;
        flipped.mount = h.mount.map(|x| -x);
        flipped.hold = h.hold.map(|x| -x);
        let mut commands = case.commands.clone();
        for cmd in &mut commands {
            cmd.initial.attitude = Quaternion(cmd.initial.attitude.0.map(|x| -x));
        }
        let negated = Table::load(flipped, &commands).unwrap();
        let mut ground = Errors::default();
        let mut motion = Errors::default();
        let mut nadir = Errors::default();
        let mut torque = policy::Peaks::default();
        let mut momentum = policy::Peaks::default();
        let run = |row: &Row| table.sample(row.time, row.orbit.as_ref());
        assert_eq!(case.rows.first().unwrap().time.0, first);
        assert_eq!(case.rows.last().unwrap().time.0, last);
        let mut replay = vec![];
        for row in &case.rows {
            let sample = run(row);
            assert_eq!(sample.time, row.time);
            let t = row.time.0 as f64 / 1e9;
            let r = sample.row.unwrap();
            ground.ground(r, row.ground, n, t);
            let other = negated.sample(row.time, row.orbit.as_ref());
            assert_eq!(sample.segment, other.segment);
            let s = other.row.unwrap();
            assert!(angle(s.attitude.0, r.attitude.0) <= 1e-12);
            assert_eq!(
                r.rate_inertial_rad_s.vector().0.map(f64::to_bits),
                s.rate_inertial_rad_s.vector().0.map(f64::to_bits)
            );
            assert_eq!(
                r.acceleration_inertial_rad_s2.vector().0.map(f64::to_bits),
                s.acceleration_inertial_rad_s2.vector().0.map(f64::to_bits)
            );
            match sample.segment {
                Segment::Hold => {
                    assert!(row.time.0 < from);
                    assert_eq!(r.attitude.0.map(f64::to_bits), h.hold.map(f64::to_bits));
                    assert_eq!(
                        [
                            r.rate_inertial_rad_s.vector().0,
                            r.acceleration_inertial_rad_s2.vector().0
                        ],
                        [[0.; 3]; 2]
                    );
                }
                Segment::Motion(i) => {
                    let dt = (row.time.0 - from) as f64 / 1e9;
                    let expected = case
                        .commands
                        .iter()
                        .position(|p| p.end > dt)
                        .unwrap_or(case.commands.len() - 1);
                    assert_eq!(i as usize, expected);
                    motion.slew(r, slew.at(expected, dt), t);
                }
                Segment::Nadir => {
                    assert!(row.time.0 >= to);
                    let k = orbit(t);
                    nadir.check(
                        r,
                        k,
                        [
                            1e-12,
                            1e-12 * n,
                            1e-12 * n * n + 1e-9 * norm(k.acceleration_inertial_rad_s2.vector().0),
                        ],
                        t,
                    );
                }
                Segment::Stopped => {
                    assert_eq!(row.time.0, last);
                    assert_eq!(to, last);
                    motion.slew(
                        r,
                        Reference {
                            attitude: Quaternion([0., 0., 0., 1.]),
                            rate_inertial_rad_s: RadPerSec::ZERO,
                            acceleration_inertial_rad_s2: RadPerSec2::ZERO,
                        },
                        t,
                    );
                }
                Segment::Outside => panic!("missing sample {t}"),
            }
            torque.observe(r.attitude.0, r.acceleration_inertial_rad_s2.vector().0);
            momentum.observe(r.attitude.0, r.rate_inertial_rad_s.vector().0);
            replay.push(bits(sample));
        }
        let mut indices: Vec<_> = (0..case.rows.len()).collect();
        for pass in 0..2 {
            if pass == 1 {
                indices.sort_by_key(|&i| (i as u64).wrapping_mul(0x9e3779b97f4a7c15));
            }
            for &i in &indices {
                assert_eq!(bits(run(&case.rows[i])), replay[i], "index {i}");
            }
        }
        let mut jumps = vec![];
        let mut previous = Reference {
            attitude: Quaternion(h.hold),
            rate_inertial_rad_s: RadPerSec::ZERO,
            acceleration_inertial_rad_s2: RadPerSec2::ZERO,
        };
        for (i, cmd) in case.commands.iter().enumerate() {
            let left = table.phase(i, cmd.start).unwrap();
            let right = table.phase(i, cmd.end).unwrap();
            let (epoch, join) = case.joins[i];
            assert_eq!(epoch, from as f64 / 1e9 + cmd.start);
            ground.ground(left, join, n, epoch);
            ground.ground(left, cmd.initial, n, epoch);
            ground.ground(right, case.ends[i], n, epoch);
            motion.slew(left, slew.at(i, cmd.start), cmd.start);
            motion.slew(right, slew.at(i, cmd.end), cmd.end);
            jumps.push(continuity(previous, left));
            previous = right;
        }
        let final_epoch = to as f64 / 1e9;
        let at_join = run(case.rows.iter().find(|r| r.time.0 == to).unwrap())
            .row
            .unwrap();
        ground.ground(at_join, case.joins.last().unwrap().1, n, final_epoch);
        jumps.push(continuity(previous, at_join));
        if let Some(stress) = &case.stress {
            let perturbed = run(stress).row.unwrap();
            ground.ground(perturbed, stress.ground, n, 60.);
            assert!(
                difference(
                    perturbed.rate_inertial_rad_s.vector().0,
                    orbit(60.).rate_inertial_rad_s.vector().0
                ) > 1e-5
            );
            assert!(
                difference(
                    perturbed.acceleration_inertial_rad_s2.vector().0,
                    orbit(60.).acceleration_inertial_rad_s2.vector().0
                ) > 1e-7
            );
        } else {
            assert!(angle(at_join.attitude.0, [0., 0., 0., 1.]) < 1e-12);
        }
        println!(
            "{} samples {ground:?} motion {motion:?} nadir {nadir:?}\njumps {jumps:?}\ntorque {torque:?}\nmomentum {momentum:?}",
            case.rows.len()
        );
    }
}

fn continuity(a: Reference, b: Reference) -> f64 {
    assert!(
        angle(a.attitude.0, b.attitude.0) <= 1e-10
            && difference(
                a.rate_inertial_rad_s.vector().0,
                b.rate_inertial_rad_s.vector().0
            ) <= 1e-12
    );
    difference(
        a.acceleration_inertial_rad_s2.vector().0,
        b.acceleration_inertial_rad_s2.vector().0,
    )
}

#[test]
fn invalid_skips_control_but_valid_preserves_errors() {
    let [c, _] = cases();
    let table = c.table();
    let feedback = [0., 0., 0.21, 0.];
    for (time, input, reason) in c.faults() {
        let result = table.sample(time, input.as_ref());
        assert_eq!(result.time, time);
        assert_eq!(result.row.unwrap_err(), reason);
        assert_eq!(bits(result), bits(table.sample(time, input.as_ref())));
        assert_eq!(policy::apply(result, feedback), Ok((Some(reason), [0.; 4])));
    }
    let valid = table.sample(Scenario(15 * SECOND), None);
    assert_eq!(
        policy::apply(valid, feedback),
        Err(TickError::OverCapacity(2))
    );
    let (status, torque) = policy::apply(valid, [0.; 4]).unwrap();
    assert!(status.is_none() && torque.iter().any(|x| x.abs() > 1e-4));
}

#[test]
fn reject_bad_tables() {
    let [c, _] = cases();
    let h = c.header;
    for header in [
        Header { version: 2, ..h },
        Header { frame: 0, ..h },
        Header {
            times: [1, 5, 4, 6],
            ..h
        },
        Header {
            clearance: [3, 2],
            ..h
        },
        Header { hold: [0.; 4], ..h },
        Header {
            mount: [f64::NAN; 4],
            ..h
        },
        Header { speed: 0.01, ..h },
        Header {
            accel: f64::INFINITY,
            ..h
        },
    ] {
        assert!(Table::load(header, &c.commands).is_err());
    }
    for fault in 0..7 {
        let mut v = c.commands.clone();
        match fault {
            0 => v[1].start += 1e-6,
            1 => v.last_mut().unwrap().end += 2e-12,
            2 => v[1].initial.attitude = Quaternion([1., 0., 0., 0.]),
            3 => {
                let mut rate = v[2].initial.rate_inertial_rad_s.vector();
                rate.0[0] = f64::NAN;
                v[2].initial.rate_inertial_rad_s = RadPerSec::new(rate);
            }
            4 => {
                v[3].initial.acceleration_inertial_rad_s2 = RadPerSec2::new(Vector3([1e-4, 0., 0.]))
            }
            5 => {
                v[1].initial.acceleration_inertial_rad_s2 = RadPerSec2::new(Vector3([0.1, 0., 0.]))
            }
            _ => v[1].end = f64::INFINITY,
        }
        assert!(Table::load(h, &v).is_err());
    }
}

#[test]
fn clear_endpoints_do_not_cover_the_interval() {
    let [c, _] = cases();
    let [start, end, half_angle] = c.cone;
    let mid = (start + end) / 2.;
    let table = c.table();
    let mut grant = c.header;
    grant.clearance[1] = start as u64 * SECOND - 1;
    let restricted = Table::load(grant, &c.commands).unwrap();
    let time = |t: f64| Scenario((t * 1e9) as u64);
    let sweep = Slew {
        hold: c.header.hold,
        moving: Some(kepler(c.elements, c.header.mount, 55.)),
    };
    // Equatorial ray perpendicular to (1,2,-2). During cruise its dot
    // product with the forbidden direction is cos(speed * (t - mid)).
    let ray = rotate(
        inverse(c.header.hold),
        [2. / 5f64.sqrt(), -1. / 5f64.sqrt(), 0.],
    );
    let cone = rotate(sweep.at(2, mid - 5.).attitude.0, ray);
    assert!(grant.clearance[1] < time(start).0 && half_angle < c.header.speed * (end - start) / 2.);
    for t in [start, mid, end] {
        let sample = table.sample(time(t), None);
        assert_eq!(sample.segment, Segment::Motion(2));
        let v = rotate(sample.row.unwrap().attitude.0, ray);
        let dot: f64 = v.iter().zip(cone).map(|(a, b)| a * b).sum();
        assert!((dot - (c.header.speed * (t - mid)).cos()).abs() < 1e-14);
        assert_eq!(dot > half_angle.cos(), t == mid);
        assert_eq!(
            restricted.sample(time(t), None).row.unwrap_err(),
            Invalid::Uncovered
        );
    }
    assert!(
        restricted
            .sample(Scenario(grant.clearance[1]), None)
            .row
            .is_ok()
    );
    println!(
        "uncovered [{start}, {end}] s, violation within {:.3} s of {mid}",
        half_angle / c.header.speed
    );
}

#[path = "guidance/navigation.rs"]
mod navigation;
