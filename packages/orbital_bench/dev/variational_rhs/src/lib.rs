// Fixed Earth J2 benchmark. Each input and output contains six consecutive
// rows of seven doubles. Column zero is state, the rest are tangent vectors.
use rustler::{Binary, Env, Error, NewBinary, NifResult};
const BYTES: usize = 42 * 8;

#[rustler::nif(schedule = "DirtyCpu")]
fn rhs<'a>(env: Env<'a>, input: Binary) -> NifResult<Binary<'a>> {
    if input.len() % BYTES != 0 || input.len() / BYTES > 4096 {
        return Err(Error::BadArg);
    }
    let mut result = NewBinary::new(env, input.len());
    for (src, dst) in input
        .chunks_exact(BYTES)
        .zip(result.as_mut_slice().chunks_exact_mut(BYTES))
    {
        let mut x = [0.0; 42];
        for (v, bytes) in x.iter_mut().zip(src.chunks_exact(8)) {
            *v = f64::from_ne_bytes(bytes.try_into().unwrap());
        }
        let r = [x[0], x[7], x[14]];
        let r2: f64 = r.iter().map(|v| v * v).sum();
        let radius = r2.sqrt();
        let central = -398600.4418 / radius.powi(3);
        let zonal = 1.5 * 0.00108262668 * 398600.4418 * 6378.1363_f64.powi(2) / radius.powi(5);
        let q = 5.0 * r[2] * r[2] / r2;
        let mut dy = [0.0; 42];
        dy[..21].copy_from_slice(&x[21..]);
        for i in 0..3 {
            let f = q - if i == 2 { 3.0 } else { 1.0 };
            dy[21 + 7 * i] = (central + zonal * f) * r[i];
            for k in 0..3 {
                let delta = if i == k { 1.0 } else { 0.0 };
                let dq = (if k == 2 { 10.0 * r[2] } else { 0.0 }) - 2.0 * q * r[k];
                let gradient = central * (delta - 3.0 * r[i] * r[k] / r2)
                    + zonal * (delta * f + r[i] * (dq - 5.0 * r[k] * f) / r2);
                for j in 1..7 {
                    dy[21 + 7 * i + j] += gradient * x[7 * k + j];
                }
            }
        }
        for (value, bytes) in dy.iter().zip(dst.chunks_exact_mut(8)) {
            bytes.copy_from_slice(&value.to_ne_bytes());
        }
    }
    Ok(result.into())
}

rustler::init!("Elixir.VariationalBench.Native");
