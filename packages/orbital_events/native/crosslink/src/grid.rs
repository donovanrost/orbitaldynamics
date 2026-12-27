use crate::geometry::*;
use rustler::{Binary, Error, NifResult};
pub fn read(buf: &[u8], i: usize) -> f64 {
    f64::from_ne_bytes(buf[8 * i..8 * i + 8].try_into().unwrap())
}
fn vec3(buf: &[u8], i: usize) -> V {
    std::array::from_fn(|j| read(buf, i + j))
}
fn blend(a: V, b: V, f: f64) -> V {
    add(a, mul(sub(b, a), f))
}
#[derive(Clone, Copy)]
pub struct Sky {
    pub pole: V,
    pub sun: V,
    pub moon: V,
}
pub type Table<'a> = (f64, f64, Binary<'a>);
pub fn sky((start, step, data): Table, t: f64) -> NifResult<Sky> {
    let n = data.len() / 72;
    let x = (t - start) / step;
    if n == 0
        || data.len() % 72 != 0
        || step <= 0.
        || !x.is_finite()
        || (n > 1 && !(0. ..=(n - 1) as f64).contains(&x))
    {
        return Err(Error::BadArg);
    }
    let i = (x as usize).min(n - 1);
    let row = |j, k| vec3(&data, 9 * j + k);
    let position = |k| {
        if n == 1 || x == i as f64 {
            return row(i, k);
        }
        // Four consecutive Lagrange nodes, one-sided at table ends.
        let count = n.min(4);
        let first = i.saturating_sub(1).min(n - count);
        let f = x - first as f64;
        let a = row(first, k);
        let b = row(first + 1, k);
        if count == 2 {
            return blend(a, b, f);
        }
        let c = row(first + 2, k);
        let (u, v, w) = (f - 1., f - 2., f - 3.);
        if count == 3 {
            return add(add(mul(a, u * v / 2.), mul(b, -f * v)), mul(c, f * u / 2.));
        }
        let d = row(first + 3, k);
        add(
            add(mul(a, -u * v * w / 6.), mul(b, f * v * w / 2.)),
            add(mul(c, -f * u * w / 2.), mul(d, f * u * v / 6.)),
        )
    };
    let pole = unit(if n == 1 {
        row(0, 0)
    } else {
        blend(row(i, 0), row((i + 1).min(n - 1), 0), x - i as f64)
    });
    let s = Sky {
        pole,
        sun: position(3),
        moon: position(6),
    };
    if !s
        .pole
        .into_iter()
        .chain(s.sun)
        .chain(s.moon)
        .all(f64::is_finite)
    {
        return Err(Error::BadArg);
    }
    Ok(s)
}
#[derive(Clone, Copy)]
pub struct State {
    pub r: V,
    pub v: V,
    pub acc: Option<V>,
    pub pose: Option<(Q, V, V)>,
}
pub type Track<'a> = (Binary<'a>, Binary<'a>, Binary<'a>);
pub fn state((rows, acc, pose): Track, i: usize) -> NifResult<(f64, State)> {
    let n = rows.len() / 56;
    if i >= n
        || rows.len() % 56 != 0
        || ![0, n * 24].contains(&acc.len())
        || ![0, n * 80].contains(&pose.len())
    {
        return Err(Error::BadArg);
    }
    let t = read(&rows, 7 * i);
    let r = vec3(&rows, 7 * i + 1);
    let v = vec3(&rows, 7 * i + 4);
    if !t.is_finite() || !r.into_iter().chain(v).all(f64::is_finite) {
        return Err(Error::BadArg);
    }
    let acc = (!acc.is_empty()).then(|| vec3(&acc, 3 * i));
    let pose = (!pose.is_empty()).then(|| {
        let j = 10 * i;
        (
            (
                read(&pose, j),
                read(&pose, j + 1),
                read(&pose, j + 2),
                read(&pose, j + 3),
            ),
            vec3(&pose, j + 4),
            vec3(&pose, j + 7),
        )
    });
    if acc.is_some_and(|a| !norm(a).is_finite())
        || pose.is_some_and(|((w, x, y, z), o, a)| {
            !((w * w + x * x + y * y + z * z - 1.).abs() < 1e-8
                && norm(o).is_finite()
                && norm(a).is_finite())
        })
    {
        return Err(Error::BadArg);
    }
    Ok((t, State { r, v, acc, pose }))
}
pub fn interpolate(a: State, b: State, h: f64, f: f64) -> State {
    let d = mul(sub(b.r, a.r), 1. / h);
    let c = sub(mul(d, 3.), add(mul(a.v, 2.), b.v));
    let e = sub(add(a.v, b.v), mul(d, 2.));
    let r = add(a.r, mul(add(a.v, mul(add(c, mul(e, f)), f)), h * f));
    let v = add(a.v, mul(add(mul(c, 2.), mul(e, 3. * f)), f));
    let acc = a.acc.zip(b.acc).map(|(a, b)| blend(a, b, f));
    let pose = a
        .pose
        .zip(b.pose)
        .map(|(((w, x, y, z), o, a), ((u, i, j, k), p, b))| {
            let g = if w * u + x * i + y * j + z * k < 0. {
                -f
            } else {
                f
            };
            let mut components = [w, x, y, z];
            for (v, next) in components.iter_mut().zip([u, i, j, k]) {
                *v = *v * (1. - f) + next * g;
            }
            let [w, x, y, z] = components;
            let l = (w * w + x * x + y * y + z * z).sqrt();
            ((w / l, x / l, y / l, z / l), blend(o, p, f), blend(a, b, f))
        });
    State { r, v, acc, pose }
}
