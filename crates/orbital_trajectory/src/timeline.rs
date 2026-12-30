use crate::ephemeris::{Ephemeris, Epoch};
mod source_ephemeris;
use super::{norm, scale, V};
pub use orbital_orientation::rotate;
use orbital_orientation::{Rotation as Matrix, Table, TimeRows};
#[derive(Clone, Copy)]
pub enum Reconstruction {
    Zonal(f64, f64),
    Cubic,
}
impl Reconstruction {
    pub fn new(spec: (u8, f64, f64)) -> Option<Self> {
        match spec {
            (0, mu, zonal) if mu.is_finite() && mu > 0. && zonal.is_finite() => {
                Some(Self::Zonal(mu, zonal))
            }
            (1, 0., 0.) => Some(Self::Cubic),
            _ => None,
        }
    }

    #[inline]
    pub fn position(
        self,
        a: [f64; 7],
        t: f64,
        next: impl FnOnce() -> Option<[f64; 7]>,
    ) -> Option<V> {
        self.reconstruct::<false>(a, t, next).map(|(r, _)| r)
    }

    #[inline]
    fn reconstruct<const FULL: bool>(
        self,
        a: [f64; 7],
        t: f64,
        next: impl FnOnce() -> Option<[f64; 7]>,
    ) -> Option<(V, Option<V>)> {
        let dt = t - a[0];
        let r = [a[1], a[2], a[3]];
        let v = [a[4], a[5], a[6]];
        match self {
            Self::Zonal(mu, zonal) if FULL => {
                let (p, w) = orbital_j2::state(r, v, dt, mu, zonal);
                Some((p, Some(w)))
            }
            Self::Zonal(mu, zonal) => Some((orbital_j2::position(r, v, dt, mu, zonal), None)),
            Self::Cubic if dt == 0. => Some((r, FULL.then_some(v))),
            Self::Cubic => {
                let b = next()?;
                let h = b[0] - a[0];
                if !(dt > 0. && dt <= h && h.is_finite()) {
                    return None;
                }
                let u = dt / h;
                let f = 1. - u;
                let position = std::array::from_fn(|i| {
                    let j = i + 1;
                    a[j] + (b[j] - a[j]) * u * u * (3. - 2. * u)
                        + h * u * f * (f * a[j + 3] - u * b[j + 3])
                });
                // Derivative in seconds, using this segment's projected width.
                let velocity = FULL.then(|| {
                    std::array::from_fn(|i| {
                        let j = i + 1;
                        (b[j] - a[j]) * 6. * u * f / h
                            + f * (1. - 3. * u) * a[j + 3]
                            + u * (3. * u - 2.) * b[j + 3]
                    })
                });
                Some((position, velocity))
            }
        }
    }
}

pub struct Source<'a> {
    table: Table<'a>,
    sun: TimeRows<'a, 4>,
    anchors: TimeRows<'a, 7>,
    step: f64,
    model: Reconstruction,
}
impl<'a> Source<'a> {
    /// Check all packed time keys once before querying the source.
    pub fn new(
        version: u32,
        environment: [&'a [u8]; 4],
        anchors: &'a [u8],
        step: f64,
        model: (u8, f64, f64),
    ) -> Option<Self> {
        Self::decode::<false>(version, environment, anchors, step, model)
    }

    /// Borrow only immutable handles produced by Orbital.Astro.Trajectory.prepare.
    /// Its pack_environment and anchor packers must have verified finite,
    /// strictly increasing Sun and anchor times and both daily keys (UTC
    /// and UTC plus TAI−UTC) on these exact packed bytes.
    /// Use [Self::new] for independent inputs, including reconstructed handles.
    pub fn from_prevalidated_times(
        version: u32,
        environment: [&'a [u8]; 4],
        anchors: &'a [u8],
        step: f64,
        model: (u8, f64, f64),
    ) -> Option<Self> {
        Self::decode::<true>(version, environment, anchors, step, model)
    }

    fn decode<const PREVALIDATED_TIMES: bool>(
        version: u32,
        [h, c, s, d]: [&'a [u8]; 4],
        anchors: &'a [u8],
        step: f64,
        model: (u8, f64, f64),
    ) -> Option<Self> {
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
        Some(Self {
            table: if PREVALIDATED_TIMES {
                Table::from_prevalidated_days(h, c, d)?
            } else {
                Table::new(h, c, d)?
            },
            sun: if PREVALIDATED_TIMES {
                TimeRows::from_prevalidated_times(s, 2)?
            } else {
                TimeRows::new(s, 2)?
            },
            anchors: if PREVALIDATED_TIMES {
                TimeRows::from_prevalidated_times(anchors, 2)?
            } else {
                TimeRows::new(anchors, 2)?
            },
            step,
            model: Reconstruction::new(model)?,
        })
    }
    pub fn anchor_count(&self) -> usize {
        self.anchors.count()
    }
    pub fn anchor(&self, i: usize) -> Option<[f64; 7]> {
        let row = self.anchors.row(i)?;
        self.valid_gap(i, row[0]).then_some(row)
    }
    #[inline]
    fn valid_gap(&self, i: usize, start: f64) -> bool {
        if i + 1 == self.anchor_count() {
            return true;
        }
        let gap = self.anchors.time(i + 1) - start;
        gap > 0. && gap <= self.step
    }
}
impl Source<'_> {
    pub fn first(&self) -> f64 {
        self.anchors.time(0)
    }
    pub fn last(&self) -> f64 {
        self.anchors.time(self.anchor_count() - 1)
    }
    pub fn sun_position(&self, t: f64) -> Option<V> {
        let i = self.sun.preceding(t)?;
        let a = self.sun.row(i)?;
        if t == a[0] {
            return Some([a[1], a[2], a[3]]);
        }
        let b = self.sun.row(i + 1)?;
        let f = (t - a[0]) / (b[0] - a[0]);
        Some(std::array::from_fn(|k| a[k + 1] * (1. - f) + b[k + 1] * f))
    }
    pub fn sun_at(&self, t: f64) -> Option<V> {
        let v = self.sun_position(t)?;
        let unit = scale(v, 1. / norm(v));
        Some(scale(unit, 1. / norm(unit)))
    }
    pub fn orientation(&self, t: f64) -> Option<Matrix> {
        self.table.orientation(t)
    }
    /// Inertial position plus the packed fixed-frame ground product.
    pub fn ground_report(&self, t: f64) -> Option<(V, [u8; 128])> {
        let r = self.position_at(Epoch::native(t).ok()?).ok()?.position_km;
        let m = self.orientation(t)?;
        let sun = self.sun_at(t)?;
        let mut out = [0; 128];
        for (b, n) in out.as_chunks_mut::<8>().0.iter_mut().zip(
            rotate(m, r)
                .into_iter()
                .chain(rotate(m, sun))
                .chain([t])
                .chain(m.into_iter().flatten()),
        ) {
            if !n.is_finite() {
                return None;
            }
            b.copy_from_slice(&n.to_be_bytes());
        }
        Some((r, out))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn bytes(values: &[f64]) -> Vec<u8> {
        values.iter().flat_map(|x| x.to_ne_bytes()).collect()
    }

    #[test]
    fn borrowed_rows_accept_unaligned_data_and_reject_bad_layouts() {
        let mut storage = vec![0];
        storage.extend(bytes(&[
            0., 7000., 0., 0., 0., 7., 0., 30., 7000., 210., 0., 0., 7., 0.,
        ]));
        let sun = bytes(&[0., 1., 0., 0., 30., 1., 0., 0.]);
        let env: [&[u8]; 4] = [&[1; 96], &[0; 144], &sun, &[0; 80]];
        let make = |version, range: std::ops::Range<usize>, step| {
            Source::new(version, env, &storage[range], step, (0, 398600., 0.))
        };
        assert!(make(2, 1..113, 30.).is_none());
        assert!(make(1, 1..112, 30.).is_none());
        assert!(make(1, 0..113, 30.).is_none());
        assert!(make(1, 1..113, 29.)
            .unwrap()
            .position_at(Epoch::native(1.).unwrap())
            .is_err());
        let source = make(1, 1..113, 30.).unwrap();
        assert_eq!(
            source
                .position_at(Epoch::native(0.).unwrap())
                .ok()
                .map(|p| p.position_km),
            Some([7000., 0., 0.])
        );
        assert_eq!(
            source
                .position_at(Epoch::native(30.).unwrap())
                .ok()
                .map(|p| p.position_km),
            Some([7000., 210., 0.])
        );
        assert!(Epoch::native(f64::NAN).is_err());
    }

    #[test]
    fn prepared_and_checked_sources_share_interpolation_and_layout_checks() {
        let h = bytes(&[0., 100., 100., 1., 0., 0., 0., 1., 0., 0., 0., 1.]);
        let sun = bytes(&[0., 1., 0., 0., 30., 0., 1., 0.]);
        let anchors = bytes(&[
            0., 7000., 0., 0., 0., 7., 0., 30., 7000., 210., 0., 0., 7., 0.,
        ]);
        let mut days = [0.; 20];
        days[10] = 30.;
        let days = bytes(&days);
        let env = [&h[..], &[0; 144], &sun, &days];
        let model = (1, 0., 0.);
        let checked = Source::new(1, env, &anchors, 30., model).unwrap();
        let prepared = Source::from_prevalidated_times(1, env, &anchors, 30., model).unwrap();
        for t in [0., 15., 30.] {
            let at = Epoch::native(t).unwrap();
            assert_eq!(checked.position_at(at), prepared.position_at(at));
            assert_eq!(
                checked.ground_report(t).unwrap(),
                prepared.ground_report(t).unwrap()
            );
        }
        assert_eq!(checked.sun_position(15.), Some([0.5, 0.5, 0.]));
        assert_eq!(checked.domain(), prepared.domain());
        assert_eq!(
            checked
                .position_at(Epoch::native(15.).unwrap())
                .unwrap()
                .position_km,
            [7000., 105., 0.]
        );
        assert!(Source::new(1, env, &[0; 112], 30., model).is_none());
        assert!(Source::from_prevalidated_times(1, env, &anchors[..111], 30., model).is_none());
        let mut bad = env;
        bad[2] = &[0; 64];
        assert!(Source::new(1, bad, &anchors, 30., model).is_none());
        bad = env;
        bad[3] = &[0; 159];
        assert!(Source::from_prevalidated_times(1, bad, &anchors, 30., model).is_none());
    }

    #[test]
    fn construction_rejects_an_invalid_outer_stencil() {
        let mut days = [0.; 40];
        for i in 0..4 {
            days[i * 10] = i as f64;
        }
        days[1] = 5.;
        let data = bytes(&days);
        let mut header = [0.; 12];
        header[1] = 100.;
        header[2] = 100.;
        let h = bytes(&header);
        let sun = bytes(&[0., 1., 0., 0., 30., 1., 0., 0.]);
        let anchors = bytes(&[
            0., 7000., 0., 0., 0., 7., 0., 30., 7000., 210., 0., 0., 7., 0.,
        ]);
        assert!(Source::new(
            1,
            [&h, &[0; 144], &sun, &data],
            &anchors,
            30.,
            (0, 398600., 0.)
        )
        .is_none());
    }
}
