//! Fixed-storage stress and rejection checks. All models enter Config::new.
use super::*;
use core::{hint::black_box, mem::size_of};
use orbital_foundation_rotation::{RadPerSec, RadPerSec2, Reference};

const X: Vector3 = Vector3([1., 0., 0.]);
const Y: Vector3 = Vector3([0., 1., 0.]);
const Z: Vector3 = Vector3([0., 0., 1.]);
const REST: Estimate = Estimate {
    attitude: Quaternion([1., 0., 0., 0.]),
    body_rate: Vector3::ZERO,
};
const TARGET: Reference = Reference {
    attitude: REST.attitude,
    rate_inertial_rad_s: RadPerSec::ZERO,
    acceleration_inertial_rad_s2: RadPerSec2::new(Vector3([-20.; 3])),
};
const DT: Interval = Interval {
    elapsed_s: 0.1,
    hold_s: 0.1,
};

fn wheel(axis: Vector3) -> Wheel<'static> {
    Wheel {
        axis_body: axis,
        capacity_nms: 15.,
        rated_nm: 2.,
        rotor_kg_m2: 1.,
        curve: &[],
    }
}
fn spec<'a>(wheels: &'a [Wheel<'a>], rows_body: &'a [Vector3]) -> Spec<'a> {
    Spec {
        vehicle: Vehicle {
            wheels,
            inertia_kg_m2: [[2., 0., 0.], [0., 3., 0.], [0., 0., 4.]],
        },
        allocation: Allocation { rows_body },
        period_s: 0.1,
        gains: (wheels.len() >= 3).then_some(Gains {
            omega_n: 0.2,
            zeta: 1.,
        }),
    }
}

fn equal(a: &mut Output, b: &mut Output) -> bool {
    let mut words = [0u64; 64];
    let mut dst = words.iter_mut();
    words::outputs(a.held(8), None, |v| *require(dst.next()) = v);
    let count = 64 - dst.len();
    let mut src = words.iter();
    let mut same = true;
    words::outputs(b.held(8), None, |v| same &= src.next() == Some(&v));
    same && src.len() == 64 - count
}

#[inline(never)]
fn exercise(m: &mut Meter, wheels: &[Wheel], rows: &[Vector3], tag: u8) {
    let cfg = require(Config::new(spec(black_box(wheels), rows), LIMIT).ok());
    let n = wheels.len();
    let mut stage = [Staged::default(); 8];
    let mut h = [14.99; 8];
    let feedback = prefix(&mut h, n);
    let demand = if n == 1 {
        super::Demand::OpenLoop(&[10.])
    } else {
        super::Demand::Track(&TARGET)
    };
    let mut published = Output::default();
    let mut baseline = Output::default();
    for i in 0..64 {
        let mut candidate = published;
        let held = candidate.held(n);
        let slots = prefix(&mut stage, n);
        let inject = i == 1;
        let (r, late) = m.measure(
            if inject { b'D' } else { tag },
            if inject { 1 } else { BUDGET },
            || tick(&cfg, &REST, demand, feedback, DT, held, slots),
        );
        check(r.is_ok() && late == inject, line!());
        check(
            prefix(&mut candidate.clips, n)
                .iter()
                .all(|c| c.rating && c.envelope && c.momentum),
            line!(),
        );
        if i == 0 {
            baseline = candidate;
        }
        check(equal(&mut candidate, &mut baseline), line!());
        published = if late { Output::default() } else { candidate };
        if inject {
            check(equal(&mut published, &mut Output::default()), line!());
        }
        if i == 2 {
            check(equal(&mut published, &mut baseline), line!());
        }
        black_box(&published);
    }
}

#[inline(never)]
fn reject(
    wheels: &[Wheel],
    rows: &[Vector3],
    estimate: Estimate,
    demand: Demand,
    h: &[f64],
    dt: Interval,
    error: TickError,
) {
    let cfg = require(Config::new(spec(black_box(wheels), rows), LIMIT).ok());
    let mut out = Output {
        body: Vector3([-0.; 3]),
        reaction: Vector3([2.; 3]),
        requested: [f64::NAN; 8],
        limited: [-1.; 8],
        clips: [Clips {
            rating: true,
            momentum: true,
            envelope: true,
        }; 8],
        trace: [Some(Envelope {
            bound_nm: 1.,
            reach_rad_s: 2.,
        }); 8],
    };
    let mut before = out;
    let mut held = out.held(wheels.len());
    let mut scratch = [Staged::default(); 8];
    let stage = prefix(&mut scratch, wheels.len());
    use TickError::*;
    match error {
        RequestedLength => held.requested_nm = &mut [],
        LimitedLength => held.limited_nm = &mut [],
        ClipsLength => held.clips = &mut [],
        TraceLength => held.trace = Some(&mut []),
        _ => {}
    }
    let r = tick(
        &cfg,
        &estimate,
        demand,
        h,
        dt,
        held,
        if error == StageLength { &mut [] } else { stage },
    );
    check(
        r.err() == Some(error) && equal(&mut out, &mut before),
        line!(),
    );
}

#[inline(never)]
fn faults() {
    use TickError::*;
    let mut xyz = [X, Y, Z].map(wheel);
    let track = super::Demand::Track(&TARGET);
    let zero = &[0.; 3];
    let bad = |e, d, h, dt, err| reject(&xyz, &[X, Y, Z], e, d, h, dt, err);
    for err in [
        RequestedLength,
        LimitedLength,
        ClipsLength,
        TraceLength,
        StageLength,
    ] {
        bad(REST, track, zero, DT, err);
    }
    bad(REST, track, &[], DT, FeedbackLength);
    bad(REST, super::Demand::OpenLoop(&[]), zero, DT, DemandLength);
    bad(REST, track, &[16.; 3], DT, OverCapacity(0));
    bad(
        REST,
        track,
        zero,
        Interval {
            elapsed_s: -1.,
            ..DT
        },
        Elapsed,
    );
    bad(REST, track, zero, Interval { hold_s: 1., ..DT }, Hold);
    bad(
        Estimate {
            attitude: Quaternion([0.; 4]),
            ..REST
        },
        track,
        zero,
        DT,
        EstimateAttitude,
    );
    bad(
        REST,
        super::Demand::Track(&Reference {
            attitude: Quaternion([0.; 4]),
            ..TARGET
        }),
        zero,
        DT,
        ReferenceAttitude,
    );
    for v in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
        let a = [v; 3];
        let open = super::Demand::OpenLoop(&a);
        reject(&xyz, &[X, Y, Z], REST, open, zero, DT, Demand(0));
        reject(&xyz, &[X, Y, Z], REST, track, &a, DT, Feedback(0));
        bad(
            Estimate {
                body_rate: Vector3(a),
                ..REST
            },
            track,
            zero,
            DT,
            BodyRate,
        );
        bad(
            Estimate {
                attitude: Quaternion([v; 4]),
                ..REST
            },
            track,
            zero,
            DT,
            EstimateAttitude,
        );
        // Exercise each bad field without staging three full references on the stack.
        let invalid = |r: Reference, err| {
            reject(
                &xyz,
                &[X, Y, Z],
                REST,
                super::Demand::Track(&r),
                zero,
                DT,
                err,
            )
        };
        invalid(
            Reference {
                attitude: Quaternion([v; 4]),
                ..TARGET
            },
            ReferenceAttitude,
        );
        invalid(
            Reference {
                rate_inertial_rad_s: RadPerSec::new(Vector3(a)),
                ..TARGET
            },
            ReferenceRate,
        );
        invalid(
            Reference {
                acceleration_inertial_rad_s2: RadPerSec2::new(Vector3(a)),
                ..TARGET
            },
            ReferenceAcceleration,
        );
        bad(REST, track, zero, Interval { elapsed_s: v, ..DT }, Elapsed);
        bad(REST, track, zero, Interval { hold_s: v, ..DT }, Hold);
    }
    let max = f64::MAX;
    bad(
        Estimate {
            body_rate: Vector3([1e200, 1e200, 0.]),
            ..REST
        },
        track,
        zero,
        DT,
        Command,
    );
    reject(
        &xyz,
        &[X, Y, Z],
        Estimate {
            body_rate: Vector3([max, 0., 0.]),
            ..REST
        },
        super::Demand::Track(&Reference {
            rate_inertial_rad_s: RadPerSec::new(Vector3([-max, 0., 0.])),
            ..TARGET
        }),
        zero,
        DT,
        TrackingRate,
    );
    let mut pair = [Wheel {
        capacity_nms: max,
        ..wheel(X)
    }; 2];
    reject(
        &pair,
        &[Vector3::ZERO; 2],
        REST,
        track,
        &[0.; 2],
        DT,
        TrackingUnsupported,
    );
    reject(
        &pair,
        &[Vector3::ZERO; 2],
        REST,
        super::Demand::OpenLoop(&[max, max]),
        &[0.; 2],
        DT,
        OpenLoopCommand,
    );
    let open = super::Demand::OpenLoop(&[0., 1.]);
    reject(
        &pair,
        &[Vector3::ZERO; 2],
        REST,
        open,
        &[max, max],
        DT,
        StoredMomentum,
    );
    reject(
        &pair,
        &[Vector3::ZERO; 2],
        REST,
        open,
        &[0., max],
        DT,
        MomentumRange(1),
    );
    pair[1].capacity_nms = 1.;
    pair[1].rotor_kg_m2 = 1. / max;
    pair[1].curve = &[(0., 1.), (f64::MAX, 0.)];
    reject(
        &pair,
        &[Vector3::ZERO; 2],
        REST,
        open,
        &[0., 1.],
        DT,
        EnvelopeSpeed(1),
    );

    xyz[1].axis_body = Vector3([0.8, 0.6, 0.]);
    let skew = [Vector3([1., -4. / 3., 0.]), Vector3([0., 5. / 3., 0.]), Z];
    reject(
        &xyz,
        &skew,
        REST,
        super::Demand::Track(&Reference {
            acceleration_inertial_rad_s2: RadPerSec2::new(Vector3([0., max * 0.3, 0.])),
            ..TARGET
        }),
        zero,
        DT,
        Request(0),
    );
    let mut five = [X, X, X, Y, Z].map(wheel);
    for w in &mut five[..3] {
        w.capacity_nms = max;
        w.rated_nm = max;
    }
    five[1].rated_nm = 1.;
    reject(
        &five,
        &[X.scale(1. / 3.), X.scale(1. / 3.), X.scale(1. / 3.), Y, Z],
        REST,
        super::Demand::OpenLoop(&[max, -max, max, 0., 0.]),
        &[0.; 5],
        DT,
        Reaction,
    );
}

#[inline(never)]
pub(super) fn run(m: &mut Meter) {
    type Data = (
        [Wheel<'static>; 8],
        [Vector3; 8],
        [[(f64, f64); 16]; 8],
        Config<'static>,
        [Staged; 8],
        Estimate,
        Reference,
        Interval,
        [f64; 8],
        [f64; 8],
        Output,
        Output,
        Observation,
    );
    report(
        b'S',
        size_of::<Data>() as u32,
        size_of::<Output>() as u32,
        size_of::<[Staged; 8]>() as u32,
    );
    check(
        matches!(
            Config::new(spec(black_box(&OVER), &OVER_ROWS), LIMIT),
            Err(ConfigError::WheelCount)
        ),
        line!(),
    );
    let points: [_; 17] = core::array::from_fn(|i| (i as f64, 1.));
    let mut wheels = [X, Y, Z, X, Y, Z, X, Y].map(wheel);
    wheels[0].curve = &points;
    check(
        matches!(
            Config::new(spec(black_box(&wheels), &[Vector3::ZERO; 8]), LIMIT),
            Err(ConfigError::CurveLength(0))
        ),
        line!(),
    );
    for n in [1, 3, 4, 8] {
        let slice = prefix(&mut wheels, n);
        let mut rows = [Vector3::ZERO; 8];
        for (w, row) in slice.iter_mut().zip(&mut rows) {
            w.curve = &points[..16];
            let count = match (n, w.axis_body) {
                (1, _) => 0,
                (4, X) => 2,
                (8, Z) => 2,
                (8, _) => 3,
                _ => 1,
            };
            *row = if count == 0 {
                Vector3::ZERO
            } else {
                Vector3(w.axis_body.0.map(|v| v / count as f64))
            };
        }
        exercise(m, slice, &rows[..n], b'0' + n as u8);
    }
    faults();
    check(m.misses == 4, line!());
}
