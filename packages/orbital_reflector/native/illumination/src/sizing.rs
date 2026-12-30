// Globally ranked members of one or more orbit classes. Arc knots are J2000 km and km/s on a ten-second mesh.
// All binary inputs use big-endian doubles, as in the indexed evaluator.
use super::{indexed::optics, read, V};
use orbital_reflector_illumination::sizing::{size, FrameSample, SizingError, Target};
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
    if frames.is_empty() || !frames.len().is_multiple_of(104) {
        return Err(Error::BadArg);
    }
    let frames = frames
        .as_chunks::<104>()
        .0
        .iter()
        .map(|b| {
            let f: [f64; 13] = std::array::from_fn(|i| read(b, i));
            if !f.iter().all(|x| x.is_finite()) {
                return Err(Error::BadArg);
            }
            Ok(FrameSample {
                time_s: f[0],
                fixed_sun_unit: [f[1], f[2], f[3]],
                inertial_to_fixed: std::array::from_fn(|i| {
                    std::array::from_fn(|j| f[4 + 3 * i + j])
                }),
            })
        })
        .collect::<NifResult<Vec<_>>>()?;
    let site = rows::<19>(&site)?[0];
    let c = std::array::from_fn(|i| site[i]);

    let target = Target {
        optics: optics(c),
        // Sizing puts the incidence limit first. Indexed and search rows reverse these two fields.
        max_incidence_deg: site[15],
        max_sun_deg: site[16],
        radius_km: site[17],
        required_w_m2: site[18],
    };
    Ok(size(&members, &frames, &target, &sizes)
        .map_err(sizing_error)?
        .into_iter()
        .map(|row| {
            row.into_iter()
                .map(|s| {
                    (
                        s.prefix,
                        s.brightest_count,
                        s.contributors,
                        s.total_w_m2,
                        s.oversized,
                        s.marginal,
                    )
                })
                .collect()
        })
        .collect())
}

fn sizing_error(error: SizingError) -> Error {
    match error {
        SizingError::Input
        | SizingError::Position
        | SizingError::Geometry
        | SizingError::Overflow => Error::BadArg,
    }
}

#[test]
fn sizing_refusals_are_badarg() {
    use SizingError::*;
    for error in [Input, Position, Geometry, Overflow] {
        assert!(matches!(sizing_error(error), Error::BadArg));
    }
}
