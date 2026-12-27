use crate::{
    geometry::*,
    grid::{read, Track},
};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

// Columns are the local ENU axes in inertial coordinates. Choose the
// largest component before dividing, including at a half turn.
fn quaternion([e, n, u]: [V; 3]) -> [f64; 4] {
    let [a, b, c] = e;
    let [d, f, g] = n;
    let [h, i, j] = u;
    let candidates = [
        [1. + a + f + j, g - i, h - c, b - d],
        [g - i, 1. + a - f - j, b + d, c + h],
        [h - c, b + d, 1. - a + f - j, g + i],
        [b - d, c + h, g + i, 1. - a - f + j],
    ];
    let k = (0..4)
        .max_by(|&x, &y| candidates[x][x].total_cmp(&candidates[y][y]))
        .unwrap();
    candidates[k].map(|v| v / (2. * candidates[k][k].sqrt()))
}
fn write<const N: usize>(buf: &mut [u8], i: usize, row: [f64; N]) {
    for (dst, x) in buf[i * N * 8..].as_chunks_mut::<8>().0.iter_mut().zip(row) {
        dst.copy_from_slice(&x.to_ne_bytes());
    }
}

type Triple = (f64, f64, f64);
#[rustler::nif(schedule = "DirtyCpu")]
fn station<'a>(
    env: Env<'a>,
    times: Binary,
    rotations: Binary,
    origin: (f64, f64, f64),
    basis: (Triple, Triple, Triple),
) -> NifResult<Track<'a>> {
    let origin = origin.into();
    let basis: [V; 3] = [basis.0.into(), basis.1.into(), basis.2.into()];
    let count = times.len() / 8;
    if count == 0 || times.len() != count * 8 || rotations.len() != count * 72 {
        return Err(Error::BadArg);
    }
    let mut rows = OwnedBinary::new(count * 56).ok_or(Error::BadArg)?;
    let mut acc = OwnedBinary::new(count * 24).ok_or(Error::BadArg)?;
    let mut pose = OwnedBinary::new(count * 80).ok_or(Error::BadArg)?;
    let spin = [0., 0., 7.292115e-5];
    let [wx, wy, wz] = basis.map(|v| dot(v, spin));
    for k in 0..count {
        let r: [V; 3] =
            std::array::from_fn(|i| std::array::from_fn(|j| read(&rotations, 9 * k + 3 * i + j)));
        if r.iter().any(|&v| (dot(v, v) - 1.).abs() > 1e-10)
            || (dot(cross(r[0], r[1]), r[2]) - 1.).abs() > 1e-10
        {
            return Err(Error::BadArg);
        }
        let transform = |v| r.map(|row| dot(row, v));
        let p = transform(origin);
        let w = transform(spin);
        let [x, y, z] = p;
        let v = cross(w, p);
        let [a, b, c] = v;
        let [q0, q1, q2, q3] = quaternion(basis.map(transform));
        write(&mut rows, k, [read(&times, k), x, y, z, a, b, c]);
        write(&mut acc, k, cross(w, v));
        write(&mut pose, k, [q0, q1, q2, q3, wx, wy, wz, 0., 0., 0.]);
    }
    Ok((rows.release(env), acc.release(env), pose.release(env)))
}
