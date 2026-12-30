mod screen;
use orbital_reflector_illumination::interval::{Block, Class, Reason, Segment, Site};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};
fn site(s: [f64; 12]) -> Site {
    Site {
        up: [s[0], s[1], s[2]],
        diameter_m_per_km: s[3],
        min_elevation_sine: s[4],
        max_sun_sine: s[5],
        min_incidence_cosine: s[6],
        dimension_m: s[7],
        max_rate_deg_s: s[8],
        ground_km: [s[9], s[10], s[11]],
    }
}
fn fields<const N: usize>(bytes: &[u8]) -> NifResult<[f64; N]> {
    if bytes.len() != 8 * N {
        return Err(Error::BadArg);
    }
    let xs =
        std::array::from_fn(|i| f64::from_be_bytes(bytes[8 * i..8 * i + 8].try_into().unwrap()));
    if xs.iter().all(|x| x.is_finite()) {
        Ok(xs)
    } else {
        Err(Error::BadArg)
    }
}

// One fixed anchor interval and up to 4,096 distinct prepared site payloads.
#[rustler::nif(schedule = "DirtyCpu")]
fn classify_interval<'a>(
    env: Env<'a>,
    block: Binary<'a>,
    sites: Binary<'a>,
) -> NifResult<Binary<'a>> {
    if block.len() != 20 * 8 {
        return Err(Error::BadArg);
    }
    let [history] = fields(&block[19 * 8..])?;

    let b = fields::<19>(&block[..19 * 8])?;
    let block = Block::prepare(Segment {
        start_km: [b[0], b[1], b[2]],
        velocity_km_s: [b[3], b[4], b[5]],
        end_km: [b[6], b[7], b[8]],
        sun_unit: [b[9], b[10], b[11]],
        angle_rad: b[12],
        duration_s: b[13],
        omega_rad_s: b[14],
        sun_rate_rad_s: b[15],
        acceleration_km_s2: b[16],
        radius_km: b[17],
        lookback_s: b[18],
        history_error_km: (history >= 0.).then_some(history),
    });
    if !sites.len().is_multiple_of(12 * 8) || sites.len() / (12 * 8) > 4096 {
        return Err(Error::BadArg);
    }
    // Per site: count, then (end sixteenth, class, reason) for each run.
    let mut packed = Vec::new();
    let mut runs = Vec::with_capacity(16);

    for src in sites.as_chunks::<96>().0 {
        Block::classify_site(block.as_ref(), site(fields(src)?), &mut runs);
        packed.push(runs.len() as u8);
        for r in &runs {
            packed.extend([
                r.end_sixteenth,
                match r.class {
                    Class::Excluded => 0,
                    Class::Interior => 1,
                    Class::Unknown => 2,
                    Class::InteriorWithHistory => 3,
                },
                match r.reason {
                    Reason::None => 0,
                    Reason::Elevation => 1,
                    Reason::Daylight => 2,
                    Reason::Shadow => 3,
                    Reason::Incidence => 4,
                    Reason::Size => 5,
                    Reason::Tracking => 8,
                },
            ]);
        }
    }
    let mut out = OwnedBinary::new(packed.len()).ok_or(Error::BadArg)?;
    out.as_mut_slice().copy_from_slice(&packed);
    Ok(Binary::from_owned(out, env))
}
