//! Host experiment. Run with rustc --test as described in the architecture guide.
//! The sample assumes one inertial frame and consistent kilometre / second inputs.
use std::ops::{Add, Mul};

#[derive(Clone, Copy)]
pub(crate) struct PositionKm<S = f64>(pub(crate) [S; 3]);
#[derive(Clone, Copy)]
pub(crate) struct MuKm3PerS2<S = f64>(pub(crate) S);
#[derive(Clone, Copy)]
pub(crate) struct AccelerationKmPerS2<S = f64>(pub(crate) [S; 3]);

pub(crate) trait Scalar: Copy + Add<Output = Self> + Mul<Output = Self> {
    fn finite(self) -> bool;
    fn positive(self) -> bool;
    fn negative(self) -> bool;
    fn negative_inverse_sqrt(self) -> Self;
}

macro_rules! real {
    ($t:ty) => {
        impl Scalar for $t {
            fn finite(self) -> bool {
                self.is_finite()
            }
            fn positive(self) -> bool {
                self > 0.0
            }
            fn negative(self) -> bool {
                self < 0.0
            }
            fn negative_inverse_sqrt(self) -> Self {
                -1.0 / self.sqrt()
            }
        }
    };
}
real!(f32);
real!(f64);

pub(crate) fn gravity<S: Scalar>(
    PositionKm(r): PositionKm<S>,
    MuKm3PerS2(mu): MuKm3PerS2<S>,
) -> Option<AccelerationKmPerS2<S>> {
    let r2 = r[0] * r[0] + r[1] * r[1] + r[2] * r[2];
    if !(r2.finite() && r2.positive() && mu.finite() && mu.positive()) {
        return None;
    }
    let k = r2.negative_inverse_sqrt();
    let scale = mu * k * k * k;
    let a = r.map(|x| x * scale);
    (scale.finite() && scale.negative() && a.iter().all(|x| x.finite()))
        .then_some(AccelerationKmPerS2(a))
}

// The ordinary call has no derivative inputs or scalar type arguments.
pub(crate) fn acceleration(r: PositionKm, mu: MuKm3PerS2) -> Option<AccelerationKmPerS2> {
    gravity(r, mu)
}

// Directional jet. Entries store the value and actual first and second derivatives.
#[derive(Clone, Copy)]
pub(crate) struct Jet(pub(crate) f64, pub(crate) f64, pub(crate) f64);
impl Add for Jet {
    type Output = Self;
    fn add(self, b: Self) -> Self {
        Self(self.0 + b.0, self.1 + b.1, self.2 + b.2)
    }
}
impl Mul for Jet {
    type Output = Self;
    fn mul(self, b: Self) -> Self {
        Self(
            self.0 * b.0,
            self.1 * b.0 + self.0 * b.1,
            self.2 * b.0 + 2.0 * self.1 * b.1 + self.0 * b.2,
        )
    }
}
impl Scalar for Jet {
    fn finite(self) -> bool {
        self.0.is_finite() && self.1.is_finite() && self.2.is_finite()
    }
    fn positive(self) -> bool {
        self.0 > 0.0
    }
    fn negative(self) -> bool {
        self.0 < 0.0
    }
    fn negative_inverse_sqrt(self) -> Self {
        let y = -1.0 / self.0.sqrt();
        let dy = -0.5 * y / self.0;
        Self(
            y,
            dy * self.1,
            dy * (self.2 - 1.5 * self.1 * self.1 / self.0),
        )
    }
}

#[test]
fn precision_and_partials() {
    let mut max_error = [0.0_f64; 3];
    for r in [[7000.0_f64, -1250.0, 800.0], [-6000.0, 2100.0, -3500.0]] {
        let mu = 398600.4418;
        let a = acceleration(PositionKm(r), MuKm3PerS2(mu)).unwrap().0;
        let small = gravity(PositionKm(r.map(|x| x as f32)), MuKm3PerS2(mu as f32))
            .unwrap()
            .0;
        let norm = r[0].hypot(r[1]).hypot(r[2]);
        for j in 0..3 {
            let seed = std::array::from_fn(|i| Jet(r[i], if i == j { 1.0 } else { 0.0 }, 0.0));
            let differentiated = gravity(PositionKm(seed), MuKm3PerS2(Jet(mu, 0.0, 0.0)))
                .unwrap()
                .0;
            for i in 0..3 {
                let same = if i == j { 1.0 } else { 0.0 };
                let Jet(value, first, second) = differentiated[i];
                assert_eq!(value, a[i]);
                let expected = -mu * r[i] / norm.powi(3);
                assert!((value - expected).abs() < 1e-14 * expected.abs());
                let gradient = mu * (3.0 * r[i] * r[j] / norm.powi(5) - same / norm.powi(3));
                let curvature = 3.0
                    * mu
                    * ((2.0 * same * r[j] + r[i]) / norm.powi(5)
                        - 5.0 * r[i] * r[j] * r[j] / norm.powi(7));
                let errors = [
                    (f64::from(small[i]) / expected - 1.0).abs(),
                    (first - gradient).abs(),
                    (second - curvature).abs(),
                ];
                for (m, e) in max_error.iter_mut().zip(errors) {
                    assert!(e.is_finite());
                    *m = m.max(e);
                }
            }
        }
    }
    println!(
        "max relative f32 error, absolute Jacobian error, absolute curvature error = {:e}, {:e}, {:e}",
        max_error[0], max_error[1], max_error[2]
    );
    assert!(max_error[0] < 1e-6 && max_error[1] < 1e-19 && max_error[2] < 1e-21);
}

#[test]
fn rejects_invalid_domain() {
    for r in [
        [0.; 3],
        [f64::NAN, 1., 1.],
        [f64::MAX, 1., 1.],
        [1e-140, 0., 0.],
        [1e140, 0., 0.],
    ] {
        assert!(acceleration(PositionKm(r), MuKm3PerS2(1.)).is_none());
    }
    for mu in [0., -1., f64::INFINITY] {
        assert!(acceleration(PositionKm([1.; 3]), MuKm3PerS2(mu)).is_none());
    }
}

#[test]
fn radial_rescaling() {
    // When x(t) = (1+t)x, acceleration scales as (1+t)^-2 near zero.
    let r = [6000., 3000., 2000.];
    let mu = 398600.4418;
    let a = acceleration(PositionKm(r), MuKm3PerS2(mu)).unwrap().0;
    let scaled = gravity(
        PositionKm(r.map(|x| Jet(x, x, 0.))),
        MuKm3PerS2(Jet(mu, 0., 0.)),
    )
    .unwrap()
    .0;
    for (Jet(value, first, second), reference) in scaled.into_iter().zip(a) {
        assert_eq!(value, reference);
        assert!((first / reference + 2.).abs() < 1e-13);
        assert!((second / reference - 6.).abs() < 1e-13);
    }
}
