use orbita::*;
use orbital_astro_numerical::{Cursor, Dynamics, Gravity, Settings, Stage};
use std::{array::from_fn, convert::Infallible, error::Error as _};

const MU: f64 = 398_600.441_8;
type V = [f64; 3];

fn row(r: V, v: V) -> Dated {
    At {
        frame: Frame(EarthCentre, Gcrf),
        stamp: Stamp {
            epoch: Tai::new(536_500_800, 1).unwrap(),
            context: Context(17),
        },
        value: State {
            position: Position::from_km(r).unwrap(),
            velocity: Velocity::from_km_per_s(v).unwrap(),
        },
    }
}
fn mass(mu: f64) -> PointMass {
    PointMass::from_km3_per_s2(mu).unwrap()
}
fn circle() -> Orbit {
    let s = (MU / 35_000.).sqrt();
    Orbit::new(mass(MU), row([6000., 3000., 2000.], [-s, 2. * s, 0.])).unwrap()
}
fn stop() -> Tai {
    Tai::new(536_501_400, 1).unwrap()
}
fn bits(v: V) -> [u64; 3] {
    v.map(f64::to_bits)
}
fn dot(a: V, b: V) -> f64 {
    a.into_iter().zip(b).map(|(x, y)| x * y).sum()
}
fn diff(a: V, b: V) -> V {
    from_fn(|i| a[i] - b[i])
}
fn bounded(v: V, tol: f64) {
    assert!(v.iter().all(|x| x.abs() <= tol), "{v:?}");
}
fn invariants(r: V, v: V) -> (f64, f64) {
    let h = from_fn(|i| {
        let (j, k) = ((i + 1) % 3, (i + 2) % 3);
        r[j] * v[k] - r[k] * v[j]
    });
    (dot(v, v) / 2. - MU / dot(r, r).sqrt(), dot(h, h).sqrt())
}

#[test]
fn inclined_circle_and_production_gravity() {
    let orbit = circle();
    let input = solver_input(&orbit.initial(), stop()).unwrap();
    let end = orbit.propagate(Run(1), stop()).unwrap();
    assert_eq!(
        end.state().stamp,
        Stamp {
            epoch: stop(),
            context: Context(17)
        }
    );
    assert_eq!(input.seconds, 600.);
    let mut baseline = Cursor::new(
        Gravity {
            mu_km3_s2: MU,
            zonal: None,
        },
        input.initial,
        0.,
        600.,
        Settings::default(),
        &[],
    )
    .unwrap();
    let ground = baseline.sample(600.).unwrap();
    let r = input.initial.position_km;
    let v = input.initial.velocity_km_s;
    let n = (MU / 7000_f64.powi(3)).sqrt();
    let (sin, cos) = (n * 600.).sin_cos();
    let exact_r = from_fn(|i| r[i] * cos + v[i] * sin / n);
    let exact_v = from_fn(|i| v[i] * cos - n * r[i] * sin);
    let (e0, h0) = invariants(r, v);
    let a = end.state().value.position.km();
    let b = end.state().value.velocity.km_per_s();
    for (name, p, w, stats) in [
        ("orbita", a, b, end.stats()),
        (
            "production",
            ground.position_km,
            ground.velocity_km_s,
            baseline.stats(),
        ),
    ] {
        let (dr, dv) = (diff(p, exact_r), diff(w, exact_v));
        let (e, h) = invariants(p, w);
        println!(
            "{name} dr={dr:?} dv={dv:?} dE={} d|h|={} {stats:?}",
            e - e0,
            h - h0
        );
        bounded(dr, 1e-6);
        bounded(dv, 1e-9);
    }
    let (dr, dv) = (diff(a, ground.position_km), diff(b, ground.velocity_km_s));
    println!("orbita minus production dr={dr:?} dv={dv:?}");
    bounded(dr, 1e-8);
    bounded(dv, 1e-11);
}

#[test]
fn exact_labels_before_solver_seconds() {
    let orbit = circle();
    let mut initial = orbit.initial();
    let epoch = initial.stamp.epoch;
    let fs = Interval::from_femtoseconds(1).unwrap();
    let zero = orbit.propagate(Run(1), epoch).unwrap();
    assert_eq!(zero.state(), initial);
    assert_eq!(zero.stats(), Stats::default());
    let next = epoch.checked_add(fs).unwrap();
    assert_eq!(orbit.propagate(Run(2), next).unwrap().stop(), next);
    assert_eq!(
        orbit
            .propagate(Run(3), stop().checked_add(fs).unwrap())
            .unwrap_err(),
        Error::Time(TimeError::Precision)
    );
    assert_eq!(
        orbit
            .propagate(Run(4), Tai::new(536_500_800, 0).unwrap())
            .unwrap_err(),
        Error::Backward
    );
    initial.stamp.epoch = Tai::MIN;
    assert_eq!(
        solver_input(&initial, Tai::MAX).unwrap_err(),
        Error::Time(TimeError::Precision)
    );
    assert_eq!(Tai::MAX.checked_add(fs), Err(TimeError::Range));
}

#[test]
fn admission_and_trial_failures_preserve_causes() {
    assert_eq!(PointMass::from_km3_per_s2(0.), Err(InvalidParameter));
    assert_eq!(
        Velocity::from_km_per_s([0., f64::NAN, 0.]),
        Err(QuantityError::NonFinite { component: 1 })
    );
    let range = ForceError::Range(Quantity::Acceleration);
    for (x, expected) in [(0., ForceError::Origin), (1e-200, range)] {
        assert_eq!(
            Orbit::new(mass(MU), row([x, 0., 0.], [0.; 3])).unwrap_err(),
            Error::Force(expected)
        );
    }
    let trial = Orbit::new(mass(1.), row([1., 0., 0.], [1e110, 0., 0.])).unwrap();
    let err = trial.propagate(Run(1), stop()).unwrap_err();
    assert_eq!(
        err,
        Error::Solver(SolverError::Force(StageError::Gravity(range)))
    );
    assert_eq!(
        err.source()
            .unwrap()
            .source()
            .unwrap()
            .source()
            .unwrap()
            .downcast_ref::<ForceError>(),
        Some(&range)
    );
    let fall = Orbit::new(mass(MU), row([7000., 0., 0.], [0.; 3])).unwrap();
    assert_eq!(
        fall.propagate(Run(2), Tai::new(536_502_000, 1).unwrap())
            .unwrap_err(),
        Error::Solver(SolverError::StepSizeUnderflow)
    );
}

#[test]
fn each_error_layer_reports_only_its_own_message() {
    let range = ForceError::Range(Quantity::Acceleration);
    let trial = Error::Solver(SolverError::Force(StageError::Gravity(range)));
    for (error, leaf) in [
        (trial, range.to_string()),
        (
            Error::Time(TimeError::Precision),
            TimeError::Precision.to_string(),
        ),
    ] {
        let mut current: &dyn std::error::Error = &error;
        while let Some(cause) = current.source() {
            assert!(!current.to_string().contains(&cause.to_string()));
            current = cause;
        }
        assert_eq!(current.to_string(), leaf);
    }
}

#[test]
fn distinguish_equal_runs_and_every_input() {
    let orbit = circle();
    let a = orbit.propagate(Run(1), stop()).unwrap();
    let b = orbit.propagate(Run(2), stop()).unwrap();
    assert_eq!(
        bits(a.state().value.position.km()),
        bits(b.state().value.position.km())
    );
    assert_eq!(
        bits(a.state().value.velocity.km_per_s()),
        bits(b.state().value.velocity.km_per_s())
    );
    for (x, y) in [(a, b), (b, a)] {
        x.check(x.run(), &orbit, stop()).unwrap();
        assert_eq!(x.check(y.run(), &orbit, stop()), Err(Mismatch::Run));
    }
    let check = |m, initial| a.check(Run(1), &Orbit::new(m, initial).unwrap(), stop());
    let initial = orbit.initial();
    assert_eq!(check(mass(MU + 1.), initial), Err(Mismatch::Model));
    let mut other = initial;
    other.stamp.context = Context(18);
    assert_eq!(check(mass(MU), other), Err(Mismatch::Context));
    for fs in [0, 2] {
        let mut other = initial;
        other.stamp.epoch = Tai::new(536_500_800, fs).unwrap();
        assert_eq!(check(mass(MU), other), Err(Mismatch::Epoch));
        assert_eq!(
            a.check(Run(1), &orbit, Tai::new(536_501_400, fs).unwrap()),
            Err(Mismatch::Stop)
        );
    }
    assert_eq!(
        a.check(Run(1), &orbit, Tai::new(536_501_401, 1).unwrap()),
        Err(Mismatch::Stop)
    );
    let mut other = initial;
    other.value.position = Position::from_km([6001., 3000., 2000.]).unwrap();
    assert_eq!(check(mass(MU), other), Err(Mismatch::State));
    let mut v = initial.value.velocity.km_per_s();
    v[2] = -0.;
    assert_eq!(
        check(mass(MU), row(initial.value.position.km(), v)),
        Err(Mismatch::State)
    );
    let axis = |z| Orbit::new(mass(MU), row([7000., 0., z], v)).unwrap();
    let x = axis(0.).propagate(Run(3), initial.stamp.epoch).unwrap();
    assert_eq!(
        x.check(Run(3), &axis(-0.), initial.stamp.epoch),
        Err(Mismatch::State)
    );
}

#[test]
fn local_field_is_bound_to_the_accepted_state() {
    let orbit = circle();
    let end = orbit.propagate(Run(4), stop()).unwrap();
    let terminal = end.state();
    let p = terminal.value.position;
    let r = p.km();
    let rho = dot(r, r).sqrt();
    let k = MU / rho.powi(3);
    let field = end.force_jacobian().unwrap();
    field.result().check(Run(4), &orbit, stop()).unwrap();
    let j = field.value();
    let raw = mass(MU).position_jacobian(p).unwrap();
    assert_eq!(j.per_s2().map(bits), raw.per_s2().map(bits));
    assert_eq!(j.acceleration().model(), mass(MU));
    assert_eq!(bits(j.acceleration().position().km()), bits(r));
    let a = j.acceleration().km_per_s2();
    assert_eq!(bits(a), bits(raw.acceleration().km_per_s2()));
    bounded(from_fn(|i| a[i] + k * r[i]), 2e-14 * k * rho);
    for (i, values) in j.per_s2().iter().enumerate() {
        bounded(
            from_fn(|h| values[h] - k * (3. * r[i] * r[h] / rho.powi(2) - f64::from(i == h))),
            3e-14 * k,
        );
    }
    let mut d = At {
        frame: terminal.frame,
        stamp: terminal.stamp,
        value: Displacement::from_km(r).unwrap(),
    };
    for v in [r, [1., -2., 0.5]] {
        d.value = Displacement::from_km(v).unwrap();
        let local = end.force_directional(d).unwrap();
        local.result().check(Run(4), &orbit, stop()).unwrap();
        let jet = local.value();
        let direct = mass(MU).directional(p, d.value).unwrap();
        assert_eq!(bits(jet.first_km_per_s2()), bits(direct.first_km_per_s2()));
        assert_eq!(
            bits(jet.second_km_per_s2()),
            bits(direct.second_km_per_s2())
        );
        assert_eq!(bits(jet.acceleration().km_per_s2()), bits(a));
        bounded(
            from_fn(|i| jet.first_km_per_s2()[i] - dot(j.per_s2()[i], v)),
            3e-14 * k * dot(v, v).sqrt(),
        );
        let b = dot(r, v) / rho.powi(2);
        let second = if v == r {
            a.map(|x| 6. * x)
        } else {
            from_fn(|i| 3. * k * (2. * b * v[i] + r[i] * (dot(v, v) / rho.powi(2) - 5. * b * b)))
        };
        bounded(
            diff(jet.second_km_per_s2(), second),
            2e-13 * k * dot(v, v) / rho,
        );
    }
    d.stamp.epoch = Tai::new(536_501_400, 0).unwrap();
    assert_eq!(
        end.force_directional(d).unwrap_err(),
        DirectionalError::Epoch
    );
    d.stamp = Stamp {
        context: Context(18),
        ..terminal.stamp
    };
    assert_eq!(
        end.force_directional(d).unwrap_err(),
        DirectionalError::Context
    );
    let initial = row([1., 0., 0.], [0.; 3]);
    let large = Orbit::new(mass(1e308), initial)
        .unwrap()
        .propagate(Run(5), initial.stamp.epoch)
        .unwrap();
    assert_eq!(
        large.force_jacobian().unwrap_err(),
        ForceError::Range(Quantity::Jacobian)
    );
    assert_eq!(large.state(), initial);
}

struct Bias(V);
impl Dynamics for Bias {
    type Error = Infallible;
    fn acceleration(&self, _: Stage) -> Result<V, Infallible> {
        Ok(self.0)
    }
}

#[test]
fn custom_output_is_only_a_new_declaration() {
    let orbit = circle();
    let a = [1e-5, -2e-5, 3e-5];
    let accepted = orbit.propagate(Run(1), stop()).unwrap();
    for r in [[0.; 3], orbit.initial().value.position.km()] {
        let v = orbit.initial().value.velocity.km_per_s();
        let input = solver_input(&row(r, v), stop()).unwrap();
        let t = input.seconds;
        let mut cursor =
            Cursor::new(Bias(a), input.initial, 0., t, Settings::default(), &[]).unwrap();
        let out = cursor.sample(t).unwrap();
        bounded(
            from_fn(|i| out.position_km[i] - r[i] - t * (v[i] + 0.5 * t * a[i])),
            1e-9,
        );
        bounded(from_fn(|i| out.velocity_km_s[i] - v[i] - t * a[i]), 1e-12);
        let other = Orbit::new(mass(MU), row(out.position_km, out.velocity_km_s)).unwrap();
        assert_eq!(accepted.check(Run(1), &other, stop()), Err(Mismatch::State));
    }
}

struct Direct(PointMass);

impl Dynamics for Direct {
    type Error = ForceError;
    fn acceleration(&self, stage: Stage) -> Result<V, ForceError> {
        let p = Position::from_km(stage.state.position_km).unwrap();
        Ok(self.0.acceleration(p)?.km_per_s2())
    }
}

#[test]
fn direct_point_mass_reproduces_state_and_steps() {
    let orbit = circle();
    let input = solver_input(&orbit.initial(), stop()).unwrap();
    let mut direct = Cursor::new(
        Direct(orbit.model()),
        input.initial,
        0.,
        input.seconds,
        Settings::default(),
        &[],
    )
    .unwrap();
    let out = direct.sample(input.seconds).unwrap();
    let end = orbit.propagate(Run(1), stop()).unwrap();
    assert_eq!(bits(out.position_km), bits(end.state().value.position.km()));
    assert_eq!(
        bits(out.velocity_km_s),
        bits(end.state().value.velocity.km_per_s())
    );
    assert_eq!(direct.stats(), end.stats());
    for s in [direct.stats(), end.stats()] {
        assert!(s.min_h.unwrap().seconds > 0.);
        assert!(s.max_h.unwrap().seconds > 0.);
    }
}
