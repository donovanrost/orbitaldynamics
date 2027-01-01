//! Motion.phase_at for a single unsplit phase. Epoch translation and
//! normalization order are observable in the battery's accumulated energy.
use std::f64::consts::PI;
type Quaternion = (f64, f64, f64, f64);
type V = [f64; 3];
pub type Rotation = [V; 3];

/// One unsplit command. Start and stop are offsets from the origin.
/// The angular rate and acceleration are expressed in the inertial frame.
#[derive(Debug, Clone, Copy)]
pub struct Phase {
    pub origin_s: f64,
    pub start_s: f64,
    pub stop_s: f64,
    pub wxyz: [f64; 4],
    pub rate_deg_s: V,
    pub accel_deg_s2: V,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PhaseError {
    Outside,
    Nonfinite,
}

impl core::fmt::Display for PhaseError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Outside => f.write_str("outside phase coverage"),
            Self::Nonfinite => f.write_str("non-finite phase value"),
        }
    }
}

impl core::error::Error for PhaseError {}

fn normalized((a, b, c, d): Quaternion) -> Quaternion {
    let n = (a * a + b * b + c * c + d * d).sqrt();
    (a / n, b / n, c / n, d / n)
}

fn increment(delta: V) -> Quaternion {
    let [x, y, z] = delta;
    let angle = (x * x + y * y + z * z).sqrt();
    if angle == 0. {
        return (1., 0., 0., 0.);
    }
    let [x, y, z] = delta.map(|v| v * (1. / angle));
    let half = angle * PI / 360.;
    let sine = half.sin();
    (
        std::hint::black_box(half).cos(),
        x * sine,
        y * sine,
        z * sine,
    )
}

impl Phase {
    /// Body-to-inertial rows strictly inside the translated phase boundaries.
    pub fn rotation_at(self, t: f64) -> Result<Rotation, PhaseError> {
        let Self {
            origin_s: origin,
            start_s: start,
            stop_s: stop,
            wxyz: [w, x, y, z],
            rate_deg_s: v,
            accel_deg_s2: acc,
        } = self;
        // The caller verifies the owner at the left edge. Stay strictly inside
        // this command's translated edges, even when an epoch rounds onto one.
        if !(origin + start < t && t < origin + stop) {
            return Err(PhaseError::Outside);
        }
        let dt = (t - origin - start).clamp(0., stop - start);
        let h = dt * dt / 2.;
        let delta = [
            v[0] * dt + acc[0] * h,
            v[1] * dt + acc[1] * h,
            v[2] * dt + acc[2] * h,
        ];
        let (a, b, c, d) = increment(delta);
        let product = (
            a * w - b * x - c * y - d * z,
            a * x + b * w + c * z - d * y,
            a * y - b * z + c * w + d * x,
            a * z + b * y - c * x + d * w,
        );
        // Q.multiply, Pointing.new!, then SolarArray.body_rotation.
        let (w, x, y, z) = normalized(normalized(normalized(product)));
        let rows = [
            [
                1. - 2. * (y * y + z * z),
                2. * (x * y - w * z),
                2. * (x * z + w * y),
            ],
            [
                2. * (x * y + w * z),
                1. - 2. * (x * x + z * z),
                2. * (y * z - w * x),
            ],
            [
                2. * (x * z - w * y),
                2. * (y * z + w * x),
                1. - 2. * (x * x + y * y),
            ],
        ];
        rows.iter()
            .flatten()
            .all(|x| x.is_finite())
            .then_some(rows)
            .ok_or(PhaseError::Nonfinite)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const PHASE: Phase = Phase {
        origin_s: 0.,
        start_s: 0.,
        stop_s: 2.,
        wxyz: [1., 0., 0., 0.],
        rate_deg_s: [0., 0., 90.],
        accel_deg_s2: [0.; 3],
    };
    #[test]
    fn translated_edges_are_scalar() {
        let cmd = Phase {
            origin_s: 820497600.,
            start_s: 0.123456789,
            stop_s: 1.123456789,
            ..PHASE
        };
        let a = cmd.origin_s + cmd.start_s;
        let b = cmd.origin_s + cmd.stop_s;
        for t in [a.next_down(), a, b, b.next_up()] {
            assert_eq!(cmd.rotation_at(t), Err(PhaseError::Outside));
        }
        for t in [a.next_up(), b.next_down()] {
            assert!(cmd.rotation_at(t).is_ok());
        }
    }
    #[test]
    fn rotation_order() {
        let m = PHASE.rotation_at(1.).unwrap();
        for (x, y) in m
            .into_iter()
            .flatten()
            .zip([0., -1., 0., 1., 0., 0., 0., 0., 1.])
        {
            assert!((x - y).abs() < 1e-12);
        }
        // 90 degrees around (1, 2, 2), composed on the inertial side.
        // One normalization gives -0.345679012345679 on the reference build.
        let moving = Phase {
            rate_deg_s: [30., 60., 60.],
            wxyz: [1., 2., 3., 2.],
            ..PHASE
        };
        assert_eq!(moving.rotation_at(1.).unwrap()[0][0], -0.3456790123456792);
        let still = Phase {
            rate_deg_s: [0.; 3],
            wxyz: [1., 2., 3., 4.],
            ..PHASE
        };
        assert_eq!(still.rotation_at(1.).unwrap()[0][0], -0.666666666666667);
        assert_eq!(
            Phase {
                wxyz: [0.; 4],
                ..still
            }
            .rotation_at(1.),
            Err(PhaseError::Nonfinite)
        );
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<PhaseError>();
};
