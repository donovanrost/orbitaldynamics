// Globally ranked members of one or more orbit classes. Arc knots are J2000 km and km/s on a ten-second mesh.
// All binary inputs use big-endian doubles, as in the indexed evaluator.
use super::{dot, geometry, overlap, read, sub, V};
use orbital_trajectory::{
    ephemeris::{Clock, Ephemeris, Epoch, Frame},
    reference_arc::ReferenceArc,
};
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

const ARC_SPACING_S: f64 = 10.;

fn bind(arc: &[[f64; 6]], member: V) -> NifResult<ReferenceArc<'_>> {
    ReferenceArc::new(
        arc,
        ARC_SPACING_S,
        orbital_trajectory::reference_arc::Member {
            delay_s: member[0],
            cos: member[1],
            sin: member[2],
        },
        Frame::Eme2000,
        Clock::Local,
    )
    .map_err(|_| Error::BadArg)
}
fn position(arc: &ReferenceArc<'_>, t: f64) -> NifResult<V> {
    Epoch::native(t)
        .and_then(|at| arc.position_at(at))
        .map(|p| p.position_km)
        .map_err(|_| Error::BadArg)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn sizing_position(arc: Binary, member: Binary, time: f64) -> NifResult<Vec<f64>> {
    Ok(position(&bind(&rows(&arc)?, rows(&member)?[0])?, time)?.to_vec())
}

type Sample = (usize, usize, usize, f64, usize, bool);

// Site = geometry constants (unit area, centered), maximum incidence,
// darkness gate, disk radius, target. Frame = offset, fixed Sun, rotation rows.
#[rustler::nif(schedule = "DirtyCpu")]
fn sizing(
    arcs: Vec<Binary>,
    members: Binary,
    frames: Binary,
    site: Binary,
    sizes: Vec<f64>,
) -> NifResult<Vec<Vec<Sample>>> {
    let arcs = arcs
        .iter()
        .map(|a| rows::<6>(a))
        .collect::<NifResult<Vec<_>>>()?;
    let members = rows::<4>(&members)?
        .into_iter()
        .map(|[index, delay, cos, sin]| {
            if index < 0. || index.fract() != 0. {
                return Err(Error::BadArg);
            }
            let arc = arcs.get(index as usize).ok_or(Error::BadArg)?;
            bind(arc, [delay, cos, sin])
        })
        .collect::<NifResult<Vec<_>>>()?;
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
        for (i, arc) in members.iter().enumerate() {
            let p = position(arc, f[0])?;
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
