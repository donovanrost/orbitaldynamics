//! Residual dipole example. The magnetic field is plant truth, never a
//! magnetometer reading or an estimator or controller input.
use orbital_attitude_simulation::*;
use orbital_foundation_rotation::{Quaternion, Vector3 as V};

#[derive(Clone, Copy)]
enum Field {
    Uniform { inertial_t: V },
    // A synthetic centred dipole fixed along inertial +Z, with reversed Earth polarity.
    Dipole { equatorial_t: f64, radius_km: f64 },
}

struct Magnetic<T> {
    inner: T,
    moment_body_a_m2: V,
    field: Field,
}

impl<T: TorqueModel> TorqueModel for Magnetic<T> {
    fn validate(&self, plant: &Model, forcing: bool) -> Result<(), Error> {
        // This example wraps a tape-free bias or NoLoad. Only the dipole
        // field consumes the orbit, so keep it private to the wrapper.
        self.inner.validate(plant, false)?;
        if !self.moment_body_a_m2.0.iter().all(|x| x.is_finite()) {
            return Err(Error::InvalidInput("magnetic moment"));
        }
        match self.field {
            Field::Uniform { inertial_t }
                if !forcing && inertial_t.0.iter().all(|x| x.is_finite()) =>
            {
                Ok(())
            }
            Field::Dipole {
                equatorial_t,
                radius_km,
            } if forcing && equatorial_t.is_finite() && radius_km.is_finite() && radius_km > 0. => {
                Ok(())
            }
            _ => Err(Error::InvalidInput("field or orbit")),
        }
    }

    fn loads(&self, stage: &Stage) -> Result<Loads, Error> {
        let base = self.inner.loads(&Stage {
            forcing: None,
            ..*stage
        })?;
        let field = match self.field {
            Field::Uniform { inertial_t } => inertial_t,
            Field::Dipole {
                equatorial_t,
                radius_km,
            } => {
                let r = stage.forcing.ok_or(Error::InvalidOrbit)?.position_km;
                let distance = r.dot(r).sqrt();
                if !distance.is_finite() || distance <= radius_km {
                    return Err(Error::InvalidOrbit);
                }
                let radial = r.scale(1. / distance);
                let axis = V([0., 0., 1.]);
                (radial.scale(3. * axis.dot(radial)) - axis)
                    .scale(equatorial_t * (radius_km / distance).powi(3))
            }
        };
        let [w, x, y, z] = stage.attitude.conjugate().0;
        let body_t = field + V([x, y, z]).rotation_term(w, field);
        Ok(Loads {
            body_nm: base.body_nm + self.moment_body_a_m2.cross(body_t),
            components: None,
        })
    }
}

pub fn check(plant: &Model, environment: Environment, mut run: Run) -> Result<(), Error> {
    let moment = 0.2;
    let field = 40e-6;
    let moment_body_a_m2 = V([moment, 0., 0.]);
    let uniform = Field::Uniform {
        inertial_t: V([0., field, 0.]),
    };
    // A half turn about Z puts the inertial +Y field along body -Y.
    run.initial.attitude = Quaternion([0., 0., 0., 1.]);
    let balanced = Magnetic {
        inner: Environment {
            bias_nm: V([0., 0., moment * field]),
            ..environment
        },
        moment_body_a_m2,
        field: uniform,
    };
    run.prepare(plant, &balanced)?.simulate(|node, d| {
        let d = d.unwrap();
        assert_eq!(d.loads.body_nm, V::ZERO);
        assert_eq!(node.attitude, run.initial.attitude);
        assert_eq!(d.body_rate_rad_s, V::ZERO);
        Ok(())
    })?;

    // Free planar magnetic pendulum. Initial energy and momentum are zero.
    let pendulum = Magnetic {
        inner: NoLoad,
        moment_body_a_m2,
        field: uniform,
    };
    let mut arc = run;
    arc.duration_s = 2400.;
    arc.step_s = 10.;
    arc.solver.max_step_s = 600.;
    let j = plant.vehicle.inertia_kg_m2[2][2];
    let out = arc.prepare(plant, &pendulum)?.simulate(|n, d| {
        let d = d.unwrap();
        let [w, _, _, z] = n.attitude.0;
        let rate = d.body_rate_rad_s.0[2];
        // In inertial coordinates the moment's Y component is m sin(theta).
        let energy = 0.5 * j * rate * rate - moment * field * (2. * w * z);
        assert!(energy.abs() < 1e-13);
        assert!((j * rate - d.impulse_inertial_nms.0[2]).abs() < 1e-11);
        assert!(d.loads.components.is_none());
        Ok(())
    })?;
    assert!(out.summary.integrator.rejected > 0);
    assert!(out.body_rate_rad_s.0[2].abs() > 1e-5);

    let dipole = Magnetic {
        inner: NoLoad,
        moment_body_a_m2,
        field: Field::Dipole {
            equatorial_t: 32e-6,
            radius_km: 6400.,
        },
    };
    assert!(run.prepare(plant, &dipole).is_err());
    let invalid = Magnetic {
        moment_body_a_m2: V([f64::NAN; 3]),
        ..pendulum
    };
    assert!(run.prepare(plant, &invalid).is_err());
    let overflow = Magnetic {
        moment_body_a_m2: V([f64::MAX, 0., 0.]),
        field: Field::Uniform {
            inertial_t: V([0., 2., 0.]),
        },
        inner: NoLoad,
    };
    assert_eq!(
        run.prepare(plant, &overflow)?
            .simulate(|_, _| Ok(()))
            .unwrap_err(),
        Error::NumericalRange
    );

    let rows =
        |radius| [0., run.duration_s].map(|t| [t, radius, 0., 0., 0., 0., 0., 0., 0., 0., 0.]);
    let tape = rows(12800.);
    let below = rows(6300.);
    let mut forced = Run {
        orbit: Some(Orbit {
            step_s: 2.,
            tape: &tape[..],
        }),
        ..run
    };
    forced.prepare(plant, &dipole)?.simulate(|n, d| {
        if n.epoch_s == run.epoch_s {
            // Equator, twice the reference radius: B = -4 µT along Z.
            assert_eq!(d.unwrap().loads.body_nm, V([0., moment * 4e-6, 0.]));
        }
        Ok(())
    })?;
    forced.orbit = Some(Orbit {
        step_s: 2.,
        tape: &below[..],
    });
    assert_eq!(
        forced
            .prepare(plant, &dipole)?
            .simulate(|_, _| panic!("invalid first sample"))
            .unwrap_err(),
        Error::InvalidOrbit
    );
    Ok(())
}
