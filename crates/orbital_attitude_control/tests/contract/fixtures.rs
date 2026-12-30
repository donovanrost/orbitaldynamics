// Transcribed from test/fixtures/dynamics_baseline. Check representation
// and caller bookkeeping using recorded torques, without evaluating a law.
use super::*;
use orbital_foundation_rotation::{Quaternion, Vector3};

#[test]
fn tracking_half_turn() {
    // tie.json, positive Z half-turn, three rated holds and a terminal row.
    let wheels = [X, Y, Z].map(wheel);
    let cfg = Config::new(spec(&wheels), LIMIT).unwrap();
    let reference = decode_reference([0., 0., 0., 1., 0., 0., 0., 0., 0., 0.]);
    let mut out = Storage::<3>::seeded();
    let mut total = (0, 0.);
    let mut elapsed_s = 0.;
    let mut h = 0_f64;
    for (w, z, rate, hold_s, command, next) in [
        (1., 0., 0., 1., 0.32000000000000006, -0.04),
        (
            0.9999968750016276,
            0.002499997395834156,
            0.009999999999999998,
            1.,
            0.3039990000005209,
            -0.08,
        ),
        (
            0.9999500004166653,
            0.009999833334167041,
            0.019999999999999997,
            0.25,
            0.287984000133333,
            -0.09,
        ),
        (
            0.99991991073704,
            0.012655912121618214,
            0.022499999999999996,
            0.,
            0.287984000133333,
            -0.09,
        ),
    ] {
        let estimate = Estimate {
            attitude: Quaternion([w, 0., 0., z]),
            body_rate: Vector3([0., 0., rate]),
        };
        let feedback = [0., 0., h];
        let p = prepare(
            &cfg,
            &estimate,
            Demand::Track(&reference),
            &feedback,
            Interval { elapsed_s, hold_s },
            out.held(),
        )
        .unwrap();
        let observation = Observation {
            status: p.status(),
            stored_nms: Vector3(feedback),
            tracking: Some(TrackingError {
                vector: Vector3([0., 0., w]),
                abs_scalar: z,
                negated: false,
                half_turn: z == 0.,
                delta_rate: estimate.body_rate,
            }),
        };
        if let Some(buf) = p.into_command_storage() {
            *buf.command_nm = Vector3([0., 0., command]);
            *buf.predicted_reaction_nm = Vector3([0., 0., 0.04]);
            buf.requested_nm.copy_from_slice(&[-0., -0., -command]);
            buf.limited_nm.copy_from_slice(&[-0., -0., -0.04]);
            buf.clips.fill(Clips::default());
            buf.clips[2].rating = true;
        }
        assert_eq!(out.command.0[2], command);
        assert_eq!(observation.tracking.unwrap().half_turn, h == 0.);
        if let Status::Commanded { hold_s } = observation.status {
            if out.clips[2].rating {
                total.0 += 1;
                total.1 += hold_s;
            }
            h += out.limited[2] * hold_s;
        }
        assert_eq!(h, next);
        elapsed_s = hold_s;
    }
    assert_eq!(total, (3, 2.25));
}

#[test]
fn open_loop_holds_and_terminal() {
    // (epoch, quaternion scalar and x, body x rate, h, applied, momentum clip)
    let start = |h, u| (0., 1., 0., 0., h, u, false);
    let second = |h, u| {
        (
            1.,
            0.9999929687582397,
            -0.00374999121094379,
            -0.015,
            h,
            u,
            true,
        )
    };
    // rated.json
    replay(
        0.05,
        &[
            start(0., 0.04),
            (
                1.,
                0.9999875000260416,
                -0.004999979166692819,
                -0.019999999999999997,
                0.04,
                0.04,
                false,
            ),
        ],
        [(1, 1.), (0, 0.)],
    );
    // capacity.json
    replay(
        0.03,
        &[
            start(0.145, 0.03),
            second(0.175, 0.025000000000000022),
            (
                2.,
                0.9998966814666689,
                -0.014374504928618964,
                -0.027500000000000007,
                0.2,
                0.,
                true,
            ),
            (
                2.25,
                0.9998413616164086,
                -0.017811558074636694,
                -0.027500000000000007,
                0.2,
                0.,
                true,
            ),
        ],
        [(0, 0.), (2, 1.25)],
    );
    // tiny.json
    replay(
        0.03,
        &[
            start(0.16999999, 0.03),
            second(0.19999999, 0.010000000023314684),
            (
                1.000001,
                0.9999929687301148,
                -0.003749998710892305,
                -0.01500000500000001,
                0.2,
                0.010000000023314684,
                true,
            ),
        ],
        [(0, 0.), (1, 9.999999999177334e-7)],
    );
}

type Row = (f64, f64, f64, f64, f64, f64, bool);
fn replay(request: f64, rows: &[Row], expected: [(usize, f64); 2]) {
    let wheels = [Wheel {
        allocation: Vector3::ZERO,
        ..wheel(X)
    }];
    let cfg = Config::new(spec(&wheels), LIMIT).unwrap();
    let mut out = Storage::<1>::seeded();
    let mut totals = [(0, 0.); 2];
    let mut h = rows[0].4;
    let mut last = 0.;
    for (i, &(t, w, x, rate, feedback, limited, momentum)) in rows.iter().enumerate() {
        assert_eq!(h.to_bits(), feedback.to_bits());
        let estimate = Estimate {
            attitude: Quaternion([w, x, 0., 0.]),
            body_rate: Vector3([rate, 0., 0.]),
        };
        let interval = Interval {
            elapsed_s: t - last,
            hold_s: rows.get(i + 1).map_or(0., |row| row.0 - t),
        };
        let demand = [request];
        let measured = [feedback];
        let p = prepare(
            &cfg,
            &estimate,
            Demand::OpenLoop(&demand),
            &measured,
            interval,
            out.held(),
        )
        .unwrap();
        let status = p.status();
        if let Some(buf) = p.into_command_storage() {
            *buf.command_nm = Vector3([-request, 0., 0.]);
            *buf.predicted_reaction_nm = Vector3([-limited, 0., 0.]);
            buf.requested_nm[0] = request;
            buf.limited_nm[0] = limited;
            buf.clips[0] = Clips {
                rating: request == 0.05,
                momentum,
                envelope: false,
            };
        }
        assert_eq!(out.limited[0].to_bits(), limited.to_bits());
        if let Status::Commanded { hold_s } = status {
            for (sum, flag) in totals
                .iter_mut()
                .zip([out.clips[0].rating, out.clips[0].momentum])
            {
                if flag {
                    sum.0 += 1;
                    sum.1 += hold_s;
                }
            }
            // Simulator-owned momentum, advanced only for an actual hold.
            h = (h + out.limited[0] * hold_s).clamp(-0.2, 0.2);
        }
        last = t;
    }
    assert_eq!(totals, expected);
    let sensor = [h - 0.01];
    let p = prepare(
        &cfg,
        &REST,
        Demand::OpenLoop(&[0.]),
        &sensor,
        FULL,
        out.held(),
    )
    .unwrap();
    assert_ne!(p.feedback()[0], h);
}
