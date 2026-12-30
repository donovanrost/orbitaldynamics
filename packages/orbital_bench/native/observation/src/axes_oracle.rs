//! Independent differentiated two-vector frame for host scoring only.
use super::oracle::{norm, rotate};
use orbital_foundation_rotation::Quaternion;
type V = [f64; 3];
use nav::State;
pub fn add(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] + b[i])
}
pub fn sub(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] - b[i])
}
pub fn scale(a: V, k: f64) -> V {
    a.map(|x| x * k)
}
pub fn dot(a: V, b: V) -> f64 {
    a.into_iter().zip(b).map(|(x, y)| x * y).sum()
}
pub fn cross([x, y, z]: V, [a, b, c]: V) -> V {
    [y * c - z * b, z * a - x * c, x * b - y * a]
}

// Value and first two time derivatives. Differentiate x = |x| e twice.
type Jet = [V; 3];
pub fn unit([x, v, a]: Jet) -> Jet {
    let d = norm(x);
    let e = scale(x, 1. / d);
    let speed = dot(e, v);
    let de = scale(sub(v, scale(e, speed)), 1. / d);
    let dd = dot(de, v) + dot(e, a);
    [
        e,
        de,
        scale(sub(sub(a, scale(e, dd)), scale(de, 2. * speed)), 1. / d),
    ]
}
pub fn product([x, v, a]: Jet, [y, w, b]: Jet) -> Jet {
    [
        cross(x, y),
        add(cross(v, y), cross(x, w)),
        add(add(cross(a, y), scale(cross(v, w), 2.)), cross(x, b)),
    ]
}

pub struct Truth {
    pub state: State,
    pub rtn: [V; 3],
    pub rate: V,
    pub accel: V,
}
impl Truth {
    pub fn new([r, v, a, j]: [V; 4]) -> Self {
        let radial = unit([r, v, a]);
        let normal = unit(product([r, v, a], [v, a, j]));
        let axes = [radial, product(normal, radial), normal];
        let angular = |k: usize| {
            scale(
                axes.iter().map(|e| cross(e[0], e[k])).fold([0.; 3], add),
                0.5,
            )
        };
        Self {
            state: [r[0], r[1], r[2], v[0], v[1], v[2]],
            rtn: axes.map(|e| e[0]),
            rate: angular(1),
            accel: angular(2),
        }
    }
}

pub fn rotation(actual: [V; 3], expected: [V; 3]) -> V {
    let mut skew = [0.; 3];
    let mut trace = 0.;
    for (x, y) in actual.into_iter().zip(expected) {
        skew = add(skew, cross(y, x));
        trace += dot(x, y);
    }
    let s = norm(skew);
    assert!(trace > 1.); // Small-error study only.
    if s == 0. {
        skew
    } else {
        scale(skew, s.atan2(trace - 1.) / s)
    }
}

pub fn axes(attitude: Quaternion) -> [V; 3] {
    // Undo the payload convention [T,-N,-R].
    [[0., 0., -1.], [1., 0., 0.], [0., -1., 0.]].map(|e| rotate(attitude.0, e))
}
