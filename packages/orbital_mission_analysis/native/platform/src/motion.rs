//! Motion.phase_at for a single unsplit phase. Epoch translation and
//! normalization order are observable in the battery's accumulated energy.
use orbital_trajectory::{dot, V};
use std::f64::consts::PI;

type Quaternion = (f64, f64, f64, f64);
type Triple = (f64, f64, f64);
pub type Command = (f64, f64, f64, Quaternion, Triple, Triple);
pub type Rotation = [V; 3];

fn normalized((a, b, c, d): Quaternion) -> Quaternion {
    let n = (a * a + b * b + c * c + d * d).sqrt();
    (a / n, b / n, c / n, d / n)
}

fn increment(delta: V) -> Quaternion {
    let angle = dot(delta, delta).sqrt();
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

pub fn rotation((origin, start, stop, (w, x, y, z), v, acc): Command, t: f64) -> Option<Rotation> {
    // The caller verifies the owner at the left edge. Stay strictly inside
    // this command's translated edges, even when an epoch rounds onto one.
    if !(origin + start < t && t < origin + stop) {
        return None;
    }
    let dt = (t - origin - start).clamp(0., stop - start);
    let h = dt * dt / 2.;
    let delta = [
        v.0 * dt + acc.0 * h,
        v.1 * dt + acc.1 * h,
        v.2 * dt + acc.2 * h,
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
    rows.iter().flatten().all(|x| x.is_finite()).then_some(rows)
}

#[test]
fn translated_edges_are_scalar() {
    let cmd = (
        820497600.,
        0.123456789,
        1.123456789,
        (1., 0., 0., 0.),
        (0., 1., 0.),
        (0., 0., 1.),
    );
    let a = cmd.0 + cmd.1;
    let b = cmd.0 + cmd.2;
    assert!(rotation(cmd, a).is_none());
    assert!(rotation(cmd, b).is_none());
    assert!(rotation(cmd, a.next_up()).is_some());
    assert!(rotation(cmd, b.next_down()).is_some());
}
