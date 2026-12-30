use super::read;
#[cfg(test)]
use super::V;
use orbital_reflector_illumination::{Evaluation, Observation, Optics, PointError, Site};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

const STATE: usize = 16 * 8;
const SITE: usize = 20 * 8;
const WORK: usize = 12;
pub(super) const OUTPUT: usize = 5 + (20 + 1 + 9) * 8;
const NONE: u32 = u32::MAX;
const LIMIT: usize = 4096;

#[inline(always)]
fn observation(b: &[u8; STATE]) -> Observation {
    let v = |i| std::array::from_fn(|j| read(b, i + j));
    Observation {
        fixed_km: v(0),
        fixed_sun_unit: v(3),
        time_s: read(b, 6),
        inertial_to_fixed: [v(7), v(10), v(13)],
    }
}
pub(super) fn optics(c: [f64; 15]) -> Optics {
    Optics {
        up: [c[0], c[1], c[2]],
        ground_km: [c[3], c[4], c[5]],
        radius_km: c[6],
        diameter_factor: c[7],
        flux_w_m2: c[8],
        area_m2: c[9],
        reflectivity: c[10],
        transmission: c[11],
        min_elevation_deg: c[12],
        solar_half_deg: c[13],
        bias_slope: c[14],
    }
}
#[inline(always)]
pub(super) fn site(b: &[u8; SITE]) -> Site {
    Site {
        optics: optics(std::array::from_fn(|i| read(b, i))),
        // Indexed and search rows put the Sun limit first. Sizing reverses these two fields.
        max_sun_deg: read(b, 15),
        max_incidence_deg: read(b, 16),
        max_rate_deg_s: read(b, 17),
        dimension_m: read(b, 18),
        target_radius_km: read(b, 19),
    }
}
#[inline(always)]
pub(super) fn encode(e: &Evaluation, dst: &mut [u8]) {
    let g = e.geometry;
    dst[0] = 0;
    dst[1..3].copy_from_slice(&e.known.to_be_bytes());
    dst[3..5].copy_from_slice(&e.passed.to_be_bytes());
    let fields = [
        g.range_km,
        g.elevation_deg,
        g.target_sun_deg,
        g.off_nadir_deg,
        g.direction[0],
        g.direction[1],
        g.direction[2],
        g.normal[0],
        g.normal[1],
        g.normal[2],
        g.normal_margin,
        g.shadow_km,
        g.incidence_deg,
        g.ground_cosine,
        g.diameter_m,
        g.power_w,
        g.irradiance_w_m2,
        g.elevation_margin_deg,
        g.horizon_margin_deg,
        e.footprint_w_m2,
        e.rate_deg_s.unwrap_or(0.),
    ];
    let words = dst[5..].as_chunks_mut::<8>().0;
    for (dst, v) in words[..21].iter_mut().zip(fields) {
        *dst = v.to_be_bytes();
    }
    for (dst, v) in words[21..].iter_mut().zip(e.margins) {
        *dst = v.to_be_bytes();
    }
}
#[inline(never)]
fn item(
    current: &[u8; STATE],
    prior: Option<&[u8; STATE]>,
    config: &[u8; SITE],
    dst: &mut [u8; OUTPUT],
) {
    match site(config).evaluate(&observation(current), prior.map(observation).as_ref()) {
        Ok(e) => encode(&e, dst),
        Err(err) => {
            dst.fill(0);
            dst[0] = match err {
                PointError::Current => 1,
                PointError::Prior => 2,
                PointError::Site => 3,
            };
        }
    }
}
fn table<const N: usize>(data: &[u8], index: u32) -> NifResult<&[u8; N]> {
    data.as_chunks::<N>()
        .0
        .get(index as usize)
        .ok_or(Error::BadArg)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn evaluate_indexed<'a>(
    env: Env<'a>,
    states: Binary<'a>,
    sites: Binary<'a>,
    work: Binary<'a>,
) -> NifResult<Binary<'a>> {
    run(env, states, sites, work)
}

#[rustler::nif]
fn evaluate_one<'a>(
    env: Env<'a>,
    states: Binary<'a>,
    sites: Binary<'a>,
    work: Binary<'a>,
) -> NifResult<Binary<'a>> {
    if work.len() != WORK {
        return Err(Error::BadArg);
    }
    run(env, states, sites, work)
}

fn run<'a>(
    env: Env<'a>,
    states: Binary<'a>,
    sites: Binary<'a>,
    work: Binary<'a>,
) -> NifResult<Binary<'a>> {
    if !states.len().is_multiple_of(STATE)
        || !sites.len().is_multiple_of(SITE)
        || !work.len().is_multiple_of(WORK)
        || work.len() / WORK > LIMIT
        || states.len() / STATE > 2 * LIMIT
        || sites.len() / SITE > LIMIT
    {
        return Err(Error::BadArg);
    }
    let mut out = OwnedBinary::new(work.len() / WORK * OUTPUT).ok_or(Error::BadArg)?;
    for (indices, dst) in work
        .as_chunks::<WORK>()
        .0
        .iter()
        .zip(out.as_mut_slice().as_chunks_mut::<OUTPUT>().0)
    {
        let index = |i: usize| u32::from_be_bytes(indices[4 * i..4 * i + 4].try_into().unwrap());
        let prior = match index(2) {
            NONE => None,
            i => Some(table(&states, i)?),
        };
        item(
            table(&states, index(0))?,
            prior,
            table(&sites, index(1))?,
            dst,
        );
    }
    Ok(Binary::from_owned(out, env))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn floats(xs: &[f64]) -> Vec<u8> {
        xs.iter().flat_map(|x| x.to_be_bytes()).collect()
    }

    fn state(p: V, sun: V, epoch: f64) -> Vec<u8> {
        let mut values = Vec::from(p);
        values.extend(sun);
        values.extend([epoch, 1., 0., 0., 0., 1., 0., 0., 0., 1.]);
        floats(&values)
    }

    fn site() -> [f64; 20] {
        [
            1., 0., 0., 6378., 0., 0., 6378., 0.005, 1361., 400., 0.9, 0.8, 3., 0.25, 0.0001, 20.,
            88., 1., 1., 0.1,
        ]
    }

    fn result(s: &[u8], p: Option<&[u8]>, c: [f64; 20]) -> (u8, u16, u16, Vec<f64>) {
        let mut dst = [0; OUTPUT];
        item(
            s.try_into().unwrap(),
            p.map(|x| x.try_into().unwrap()),
            &floats(&c).try_into().unwrap(),
            &mut dst,
        );
        (
            dst[0],
            u16::from_be_bytes([dst[1], dst[2]]),
            u16::from_be_bytes([dst[3], dst[4]]),
            (0..9).map(|i| read(&dst[5..], 21 + i)).collect(),
        )
    }

    #[test]
    fn shadow_boundary_and_degenerate_reflection_have_independent_masks() {
        let radius: f64 = 6378.;
        for (y, lit) in [
            (radius.next_down(), false),
            (radius, true),
            (radius.next_up(), true),
        ] {
            let row = state([-200., y, 0.], [1., 0., 0.], 1.);
            let (status, k, p, m) = result(&row, None, site());
            assert_eq!(status, 0);
            assert_eq!(m[3] >= 0., lit);
            assert_eq!(p & 8 != 0, lit);
            assert_eq!(k & 192, 0);
        }
        let row = state([7000., 0., 0.], [1., 0., 0.], 1.);
        let (_, k, p, m) = result(&row, None, site());
        assert!(k & 16 != 0 && p & 16 == 0 && m[4] < 0.);
    }

    #[test]
    fn strict_and_inclusive_checks_at_adjacent_elevations() {
        let row = state([6800., 1200., 0.], [0., 1., 0.], 2.);
        let mut c = site();
        c[12] = 0.;
        let elevation = result(&row, None, c).3[1];
        for limit in [elevation.next_down(), elevation, elevation.next_up()] {
            c[12] = limit;
            c[13] = limit;
            let (_, _, pass, _) = result(&row, None, c);
            assert_eq!(pass & 1 != 0, elevation > limit);
            assert_eq!(pass & 2 != 0, elevation >= limit);
        }
    }

    #[test]
    fn item_errors_clear_all_output_and_distinguish_prior() {
        let good = state([6900., 0., 0.], [0., 1., 0.], 2.);
        let bad = state([0.; 3], [0., 1., 0.], 1.);
        let mut invalid = site();
        invalid[6] = 0.;
        for (s, p, config, status) in [
            (&bad, Some(bad.as_slice()), invalid, 3),
            (&bad, Some(bad.as_slice()), site(), 1),
            (&bad, None, site(), 1),
            (&good, Some(bad.as_slice()), site(), 2),
            (&good, Some(good.as_slice()), site(), 2),
        ] {
            let (actual, k, b, m) = result(s, p, config);
            assert_eq!((actual, k, b), (status, 0, 0));
            assert!(m.iter().all(|n| *n == 0.));
        }
    }
}
