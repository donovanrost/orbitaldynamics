//! The borrowed trajectory is valid only for the calling NIF's environment.
use orbital_orientation_wire::{table, Records};
use orbital_trajectory::{GroundReport, Reconstruction, Samples, Source};
use rustler::{Binary, Error, NifResult};

pub type Handle<'a> = (
    (u32, Binary<'a>, Binary<'a>, Binary<'a>, Binary<'a>),
    Binary<'a>,
    f64,
    (u8, f64, f64),
);

#[inline]
pub fn reconstruction(spec: (u8, f64, f64)) -> Option<Reconstruction> {
    match spec {
        (0, mu, zonal) => orbital_trajectory::Coast::from_prepared(
            mu,
            orbital_trajectory::Zonal { km5_s2: zonal },
        )
        .ok()
        .map(Reconstruction::zonal),
        (1, 0., 0.) => Some(Reconstruction::cubic()),
        _ => None,
    }
}

pub fn decode(((version, h, c, s, d), anchors, step, model): Handle<'_>) -> NifResult<Source<'_>> {
    source(
        version,
        [h.as_slice(), c.as_slice(), s.as_slice(), d.as_slice()],
        anchors.as_slice(),
        step,
        model,
    )
    .ok_or(Error::BadArg)
}

/// Only for the immutable handle produced by Orbital.Astro.Trajectory.prepare.
/// pack_environment and the anchor packers verified the projected Sun and
/// anchor times, both daily keys, and gap bounds on these exact binaries.
#[inline]
pub fn source<'a>(
    version: u32,
    [h, c, s, d]: [&'a [u8]; 4],
    anchors: &'a [u8],
    step: f64,
    model: (u8, f64, f64),
) -> Option<Source<'a>> {
    if version != 1 || h.len() < 96 || !step.is_finite() || step <= 0. {
        return None;
    }
    if d.is_empty()
        || d.len() > 100_000 * 80
        || c.len() > 100_000 * 24
        || s.len() > 100_000 * 32
        || anchors.len() > 100_000 * 56
        || h.len() > 112 + 100_000 * 24
    {
        return None;
    }
    Source::new(
        table(h, c, d)?,
        Samples::from_prevalidated_times(Records::from_ne_bytes(s)?)?,
        Samples::from_prevalidated_times(Records::from_ne_bytes(anchors)?)?,
        step,
        reconstruction(model)?,
    )
    .ok()
}

pub fn grid(bytes: &[u8]) -> Option<Records<'_, f64>> {
    Records::from_ne_bytes(bytes)
}

#[inline]
pub fn encode(report: &GroundReport) -> [u8; 128] {
    let mut out = [0; 128];
    let fields = report
        .fixed_km
        .into_iter()
        .chain(report.fixed_sun_unit)
        .chain([report.time_s])
        .chain(report.inertial_to_fixed.into_iter().flatten());
    for (dst, value) in out.as_chunks_mut::<8>().0.iter_mut().zip(fields) {
        *dst = value.to_be_bytes();
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use orbital_trajectory::{
        contacts,
        ephemeris::{Ephemeris, Epoch, OrbitError},
        OrbitSample, SunSample,
    };

    fn bytes(values: &[f64]) -> Vec<u8> {
        values.iter().flat_map(|x| x.to_ne_bytes()).collect()
    }
    const MODEL: (u8, f64, f64) = (1, 0., 0.);
    #[test]
    fn native_rows_match_typed_samples_and_grid() {
        let h = bytes(&[0., 100., 100., 1., 0., 0., 0., 1., 0., 0., 0., 1.]);
        let s = bytes(&[0., 1e8, 0., 0., 30., 0., 1e8, 0.]);
        let a = bytes(&[
            0., 7000., 0., 0., 0., 7., 0., 30., 7000., 210., 0., 0., 7., 0.,
        ]);
        let d = bytes(&[
            0., 0., 0., 0., 0., 0., 0., 0., 0., 0., 30., 0., 0., 0., 0., 0., 0., 0., 0., 0.,
        ]);
        let c = [0; 144];
        let sun = [
            SunSample {
                utc_s: 0.,
                position_km: [1e8, 0., 0.],
            },
            SunSample {
                utc_s: 30.,
                position_km: [0., 1e8, 0.],
            },
        ];
        let anchors = [0., 30.].map(|utc_s| OrbitSample {
            utc_s,
            position_km: [7000., 7. * utc_s, 0.],
            velocity_km_s: [0., 7., 0.],
        });
        let typed = Source::new(
            table(&h, &c, &d).unwrap(),
            Samples::new(&sun).unwrap(),
            Samples::new(&anchors).unwrap(),
            30.,
            Reconstruction::cubic(),
        )
        .unwrap();
        let times = [0., 15., 30.];
        let radii = orbital_trajectory::DiskRadii {
            source_km: 695700.,
            occulter_km: 6378.,
        };
        let controls = contacts::ContactControls {
            time_tolerance_s: 0.01,
            max_iterations: 64,
            max_evaluations: 10000,
            near_zero_margin: 0.,
        };
        let expected = contacts::search(&typed, &times, radii, controls).unwrap();
        for offset in 0..8 {
            let storage = [&s, &a, &bytes(&times)].map(|v| {
                let mut data = vec![0; offset];
                data.extend(v);
                data.push(0);
                data
            });
            let [s, a, g] = storage.each_ref().map(|v| &v[offset..v.len() - 1]);
            let env = [&h[..], &c, s, &d];
            let decoded = source(1, env, a, 30., MODEL).unwrap();
            assert_eq!(typed.domain(), decoded.domain());
            for t in times {
                let r = typed.ground_report(t).unwrap();
                let result = decoded.ground_report(t).unwrap();
                assert_eq!(
                    r.inertial_km.map(f64::to_bits),
                    result.inertial_km.map(f64::to_bits)
                );
                let fields: Vec<_> = r
                    .fixed_km
                    .into_iter()
                    .chain(r.fixed_sun_unit)
                    .chain([t])
                    .chain(r.inertial_to_fixed.into_iter().flatten())
                    .flat_map(f64::to_be_bytes)
                    .collect();
                assert_eq!(&encode(&result)[..], fields);
            }
            assert_eq!(
                contacts::search_records(&decoded, grid(g).unwrap(), radii, controls).unwrap(),
                expected
            );
            let at = Epoch::native(1.).unwrap();
            assert_eq!(
                source(1, env, a, 29., MODEL).unwrap().position_at(at),
                Err(OrbitError::Gap(at))
            );
            for delta in [-1, 1] {
                let [ss, aa, gg] = storage
                    .each_ref()
                    .map(|v| &v[offset..(v.len() - 1).checked_add_signed(delta).unwrap()]);
                assert!(source(1, [&h, &c, ss, &d], a, 30., MODEL).is_none());
                assert!(source(1, env, aa, 30., MODEL).is_none());
                assert!(grid(gg).is_none());
            }
        }
        let env = [&h[..], &c, &s, &d];
        assert!(source(2, env, &a, 30., MODEL).is_none());
        for step in [0., -1., f64::NAN, f64::INFINITY] {
            assert!(source(1, env, &a, step, MODEL).is_none())
        }
        for i in 0..4 {
            let mut bad = env;
            bad[i] = &[];
            assert!(source(1, bad, &a, 30., MODEL).is_none())
        }
        assert!(source(1, env, &[], 30., MODEL).is_none());
        assert!(contacts::search_records(&typed, grid(&[]).unwrap(), radii, controls).is_err());
    }

    #[test]
    fn only_supported_model_tags_are_accepted() {
        for m in [
            (0, 0., 0.),
            (0, -1., 0.),
            (0, f64::NAN, 0.),
            (0, 1., f64::INFINITY),
            (1, 1., 0.),
            (1, 0., 1.),
            (2, 0., 0.),
        ] {
            assert!(reconstruction(m).is_none());
        }
        assert!(reconstruction((0, 398600., 0.)).is_some());
        assert!(reconstruction((1, -0., 0.)).is_some());
    }
}
