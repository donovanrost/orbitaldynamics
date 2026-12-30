// Share only the test parser. Model, grid, samples and summaries come from
// the frozen ground files, without a dependency on the controller's harness.
use orbital_foundation_rotation::Quaternion;
use orbital_foundation_rotation::Vector3;
#[path = "../../orbital_attitude_control/tests/support/json.rs"]
mod json;
use json::Json;
use orbital_attitude_simulation::*;

fn close(x: f64, y: f64, floor: f64) {
    assert!((x - y).abs() <= floor + 1e-9 * y.abs(), "{x} vs {y}");
}
fn compare(a: &[f64], b: &Json, floor: f64) {
    assert_eq!(a.len(), b.array().len());
    for (x, y) in a.iter().zip(b.numbers()) {
        close(*x, y, floor)
    }
}

#[test]
fn frozen_ground_arcs() {
    for name in [
        "free",
        "gyrostat",
        "bias",
        "rated",
        "tiny",
        "reversal",
        "envelope",
        "capacity",
        "regulation",
        "tie",
        "stable",
    ] {
        let path =
            format!("../../packages/orbital_attitude/test/fixtures/dynamics_baseline/{name}.json");
        let case = Json::parse(&std::fs::read_to_string(path).unwrap());
        let m = &case["input"]["model"];
        let opts = &case["input"]["options"];
        let out = &case["output"];
        let rows = out["rows"].array();
        let curves: Vec<Vec<(f64, f64)>> = m["wheels"]
            .array()
            .iter()
            .map(|w| {
                w["curve"]
                    .array()
                    .iter()
                    .map(|p| p.vector::<2>().into())
                    .collect()
            })
            .collect();
        let wheels: Vec<_> = m["wheels"]
            .array()
            .iter()
            .zip(&curves)
            .map(|(w, curve)| Wheel {
                axis_body: Vector3(w["axis"].vector()),
                capacity_nms: w["cap"].number(),
                rated_nm: w["rated"].number(),
                rotor_kg_m2: w["rotor"].number(),
                curve,
            })
            .collect();
        let allocation: Vec<_> = m["wheels"]
            .array()
            .iter()
            .map(|w| Vector3(w["allocation"].vector()))
            .collect();
        let model = Model {
            vehicle: Vehicle {
                inertia_kg_m2: std::array::from_fn(|i| m["j"].array()[i].vector()),
                wheels: &wheels,
            },
            allocation: Allocation {
                rows_body: &allocation,
            },
        };
        let environment = Environment {
            inertia_kg_m2: model.vehicle.inertia_kg_m2,
            spin_rad_s: WGS84_SPIN_RAD_S,
            solar_radius_km: SOLAR_RADIUS_KM,
            flux_w_m2: SOLAR_FLUX_W_M2,
            bias_nm: Vector3(m["bias_nm"].vector()),
            plates: &[],
            drag: false,
            srp: false,
            gravity_gradient: false,
            radius_km: m["radius_km"].number(),
            mu_km3_s2: m["mu_km3_s2"].number(),
        };
        let references: Vec<ReferenceRow> = out["guidance"]
            .array()
            .iter()
            .map(|r| {
                let [a, b, c, d] = r["quaternion"].vector();
                let [x, y, z] = r["spatial_rad_s"].vector();
                let [u, v, w] = r["spatial_rad_s2"].vector();
                [a, b, c, d, x, y, z, u, v, w]
            })
            .collect();
        let command = opts.get("wheel_command").map(Json::numbers);
        let mode = if let Some(g) = opts.get("tracking") {
            Mode::IdealTracking {
                tick_s: 1.,
                settle_s: opts["settle_s"].number(),
                references: &references[..],
                gains: Gains {
                    omega_n: g["omega_n"].number(),
                    zeta: g["zeta"].number(),
                },
            }
        } else if let Some(command_nm) = &command {
            Mode::OpenLoop {
                tick_s: 1.,
                command_nm,
            }
        } else {
            Mode::Passive
        };
        let first = &rows[0];
        let h = first["wheel_momentum_nms"].numbers();
        let run: Run = Run {
            initial: Initial {
                attitude: Quaternion(first["quaternion"].vector()),
                body_rate_rad_s: Vector3(first["body_rate_rad_s"].vector()),
                wheel_momentum_nms: &h,
            },
            epoch_s: 0.,
            duration_s: opts["duration_s"].number(),
            step_s: 1.,
            mode,
            orbit: None,
            solver: Solver::default(),
            diagnostics: true,
        };
        let plan = run.prepare(&model, &environment).unwrap();
        assert_eq!(plan.outputs(), rows.len());
        let mut samples = rows.iter();
        let result = plan
            .simulate(|node, d| {
                let row = samples.next().unwrap();
                let d = d.unwrap();
                assert_eq!(node.epoch_s, row["epoch_s"].number());
                let q = row["quaternion"].vector::<4>();
                let sign = node
                    .attitude
                    .0
                    .iter()
                    .zip(q)
                    .map(|(a, b)| a * b)
                    .sum::<f64>()
                    .signum();
                let chord = node
                    .attitude
                    .0
                    .iter()
                    .zip(q)
                    .map(|(a, b)| (a - sign * b).powi(2))
                    .sum::<f64>()
                    .sqrt();
                assert!(4. * (0.5 * chord).asin() <= 1e-10);
                compare(
                    &node.spatial_rate_deg_s.0,
                    &row["angular_velocity_deg_s"],
                    1e-8,
                );
                compare(&d.body_rate_rad_s.0, &row["body_rate_rad_s"], 1e-10);
                compare(d.wheel_momentum_nms, &row["wheel_momentum_nms"], 1e-10);
                compare(d.requested_wheel_nm, &row["requested_wheel_nm"], 1e-11);
                compare(d.applied_wheel_nm, &row["applied_wheel_nm"], 1e-11);
                compare(&d.reaction_nm.0, &row["reaction_nm"], 1e-11);
                compare(&d.command_nm.0, &row["command_nm"], 1e-11);
                compare(
                    &d.impulse_inertial_nms.0,
                    &row["impulse_inertial_nms"],
                    1e-10,
                );
                compare(
                    &d.momentum_inertial_nms.0,
                    &row["momentum_inertial_nms"],
                    1e-10,
                );
                close(d.locked_energy_j, row["locked_energy_j"].number(), 1e-12);
                close(d.norm_defect, row["norm_defect"].number(), 1e-12);
                close(
                    d.tracking_error_deg,
                    row["tracking_error_deg"].number(),
                    1e-8,
                );
                close(d.rate_error_deg_s, row["rate_error_deg_s"].number(), 1e-8);
                Ok(())
            })
            .unwrap();
        assert!(samples.next().is_none());
        let s = result.summary;
        let expected = &out["summary"];
        assert_eq!(s.error_samples as f64, expected["error_samples"].number());
        close(s.max_error_deg, expected["max_error_deg"].number(), 1e-8);
        close(s.rms_error_deg, expected["rms_error_deg"].number(), 1e-8);
        close(
            s.max_momentum_residual_nms,
            expected["max_momentum_residual_nms"].number(),
            1e-10,
        );
        if std::env::var("ATTITUDE_EXACT").as_deref() == Ok("1") {
            let i = &expected["integrator"];
            assert_eq!(s.integrator.accepted as f64, i["accepted"].number());
            assert_eq!(s.integrator.rejected as f64, i["rejected"].number());
            assert_eq!(s.integrator.rhs as f64, i["rhs"].number());
        }
        assert_eq!(s.wheels.len(), wheels.len());
        for (w, e) in s.wheels.iter().zip(expected["wheels"].array()) {
            for (key, (count, seconds)) in [
                ("momentum", w.momentum),
                ("torque", w.torque),
                ("envelope", w.envelope),
            ] {
                assert_eq!([count as f64, seconds], e[key].vector(), "{name} {key}");
            }
            close(w.peak_momentum_nms, e["peak_momentum_nms"].number(), 1e-10);
            close(w.margin_nms, e["margin_nms"].number(), 1e-10);
            close(w.peak_torque_nm, e["peak_torque_nm"].number(), 1e-11);
        }
    }
}
