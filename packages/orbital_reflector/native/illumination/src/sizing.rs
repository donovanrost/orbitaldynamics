// A single shell. Arc knots are J2000 km and km/s on a ten-second mesh.
// All binary inputs use big-endian doubles, as in the indexed evaluator.
use super::{dot, geometry, overlap, read, sub, V};
use rustler::{Binary, Error, NifResult};

fn rows<const N: usize>(b: &[u8]) -> NifResult<Vec<[f64; N]>> {
    if b.is_empty() || !b.len().is_multiple_of(N * 8) {
        return Err(Error::BadArg);
    }
    b.chunks_exact(N * 8)
        .map(|r| {
            let a = std::array::from_fn(|i| read(r, i));
            if a.iter().all(|x| x.is_finite()) {
                Ok(a)
            } else {
                Err(Error::BadArg)
            }
        })
        .collect()
}

fn position(arc: &[[f64; 6]], [delay, c, s]: [f64; 3], t: f64) -> NifResult<V> {
    let x = (t + delay) / 10.;
    if !(0.0..(arc.len() - 1) as f64).contains(&x) {
        return Err(Error::BadArg);
    }
    let i = x as usize;
    let u = x - i as f64;
    let a = &arc[i];
    let b = &arc[i + 1];
    let w = u * u * (3. - 2. * u);
    let l = 10. * u * (1. - u) * (1. - u);
    let r = 10. * u * u * (u - 1.);
    let [x, y, z]: V =
        std::array::from_fn(|j| a[j] + w * (b[j] - a[j]) + l * a[j + 3] + r * b[j + 3]);
    Ok([c * x - s * y, s * x + c * y, z])
}

#[rustler::nif(schedule = "DirtyCpu")]
fn sizing_position(arc: Binary, member: Binary, time: f64) -> NifResult<Vec<f64>> {
    Ok(position(&rows(&arc)?, rows(&member)?[0], time)?.to_vec())
}

type Sample = (usize, usize, usize, f64, usize, bool);

// Site = geometry constants (unit area, centered), maximum incidence,
// darkness gate, disk radius, target. Frame = offset, fixed Sun, rotation rows.
#[rustler::nif(schedule = "DirtyCpu")]
fn sizing(
    arc: Binary,
    members: Binary,
    frames: Binary,
    site: Binary,
    sizes: Vec<f64>,
) -> NifResult<Vec<Vec<Sample>>> {
    let arc = rows::<6>(&arc)?;
    let members = rows::<3>(&members)?;
    let frames = rows::<13>(&frames)?;
    let site = rows::<19>(&site)?[0];
    let c = std::array::from_fn(|i| site[i]);
    let up = [c[0], c[1], c[2]];
    let origin = [c[3], c[4], c[5]];
    let sine = c[12].to_radians().sin();
    if sizes.is_empty() || sizes.iter().any(|x| !x.is_finite() || *x <= 0.) || site[18] <= 0. {
        return Err(Error::BadArg);
    }
    let mut beams = Vec::new();
    let mut powers = Vec::new();
    let mut output = Vec::with_capacity(frames.len());
    for f in frames {
        beams.clear();
        let mut state = [0u8; 48];
        for j in 0..3 {
            state[24 + 8 * j..32 + 8 * j].copy_from_slice(&f[1 + j].to_be_bytes());
        }
        for (i, m) in members.iter().enumerate() {
            let p = position(&arc, *m, f[0])?;
            let fixed = std::array::from_fn(|j| dot([f[4 + 3 * j], f[5 + 3 * j], f[6 + 3 * j]], p));
            let d = sub(fixed, origin);
            let h = dot(d, up);
            // Leave near-boundary comparisons to the shared angular test.
            if h < -1e-8 || h * h < (sine * sine - 1e-13) * dot(d, d) {
                continue;
            }
            for j in 0..3 {
                state[8 * j..8 * j + 8].copy_from_slice(&fixed[j].to_be_bytes());
            }
            let g = geometry(&state, c).ok_or(Error::BadArg)?;
            if g[17] >= 0.
                && g[18] > 0.
                && g[2] <= site[16]
                && g[10] >= 0.
                && g[11] >= 0.
                && g[12] <= site[15]
            {
                let value =
                    g[16] * overlap::fraction(site[17] * g[13], site[17], g[14] / 2000., 0.);
                beams.push((i + 1, value, 0.05 * g[14]));
            }
        }
        let mut samples = Vec::with_capacity(sizes.len());
        for &size in &sizes {
            powers.clear();
            let mut sum = 0.;
            let mut prefix = 0;
            let mut marginal = false;
            let target = site[18];
            for &(rank, value, limit) in &beams {
                if size > limit {
                    continue;
                }
                let power = value * size * size;
                powers.push(power);
                sum += power;
                if (sum - target).abs() <= 1e-12 * target {
                    marginal = true;
                }
                if prefix == 0 && sum - target > 1e-12 * target {
                    prefix = rank;
                }
            }
            let mut count = 0;
            if prefix != 0 {
                powers.sort_unstable_by(|a, b| b.total_cmp(a));
                let mut bright = 0.;
                for power in &powers {
                    count += 1;
                    bright += power;
                    if (bright - target).abs() <= 1e-12 * target {
                        marginal = true;
                    }
                    if bright - target > 1e-12 * target {
                        break;
                    }
                }
            }
            if !sum.is_finite() {
                return Err(Error::BadArg);
            }
            samples.push((
                prefix,
                count,
                powers.len(),
                sum,
                beams.len() - powers.len(),
                marginal,
            ));
        }
        output.push(samples);
    }
    Ok(output)
}
