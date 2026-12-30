//! Shared decoding of Orbital.Astro.EarthOrientation.Timeline's immutable binaries.
pub use orbital_orientation::Records;
use orbital_orientation::{Days, Eop, Grid, Leaps, Pole, Scale, Table};

#[inline]
pub fn table<'a>(header: &'a [u8], cip: &'a [u8], days: &'a [u8]) -> Option<Table<'a>> {
    let (head, extra) = header.split_at_checked(96)?;
    let mut words = head.chunks_exact(8).map(number);
    let [first_tt_s, last_tt_s, step_s] = std::array::from_fn(|_| words.next().unwrap());
    let bias = std::array::from_fn(|_| std::array::from_fn(|_| words.next().unwrap()));
    let corrections = if extra.is_empty() {
        None
    } else {
        let (meta, data) = extra.split_at_checked(16)?;
        Some(Grid {
            first_tt_s: number(&meta[..8]),
            step_s: number(&meta[8..]),
            samples: Records::from_ne_bytes(data)?,
        })
    };
    let pole = Pole {
        grid: Grid {
            first_tt_s,
            step_s,
            samples: Records::from_ne_bytes(cip)?,
        },
        last_tt_s,
        bias,
    };
    // Series.ordered_days? checks UTC and UTC + offset on these exact bytes.
    let days = if days.is_empty() {
        None
    } else {
        Some(Days::from_prevalidated_days(Records::from_ne_bytes(days)?)?)
    };
    Table::new(pole, corrections, days).ok()
}
#[inline]
fn number(bytes: &[u8]) -> f64 {
    f64::from_ne_bytes(bytes.try_into().unwrap())
}

pub fn fixed(bytes: &[u8]) -> Option<Option<Eop>> {
    match bytes.len() {
        0 => Some(None),
        40 => {
            let [ut1_minus_utc_s, x_pole_rad, y_pole_rad, dx_rad, dy_rad] =
                std::array::from_fn(|i| {
                    f64::from_ne_bytes(bytes[i * 8..][..8].try_into().unwrap())
                });
            Some(Some(Eop {
                ut1_minus_utc_s,
                x_pole_rad,
                y_pole_rad,
                dx_rad,
                dy_rad,
            }))
        }
        _ => None,
    }
}

pub fn scale(code: u8) -> Option<Scale> {
    match code {
        0 => Some(Scale::Utc),
        1 => Some(Scale::Tai),
        2 => Some(Scale::Tt),
        _ => None,
    }
}

/// Access, state and epoch batches explicitly distinguish TDB from scalar replay.
pub fn scale_with_tdb(code: u8) -> Option<Scale> {
    match code {
        3 => Some(Scale::Tdb),
        _ => scale(code),
    }
}

/// Timeline.pack uses the selected LeapSeconds publication, newest first.
pub fn leaps(bytes: &[u8]) -> Option<Leaps<'_>> {
    if bytes.len() > 24000 {
        return None;
    }
    Some(Leaps::from_prevalidated_entries(Records::from_ne_bytes(
        bytes,
    )?))
}

#[cfg(test)]
mod tests {
    use super::*;
    use orbital_orientation::{DailyRow, Instant, Leap, Policy, Predicted};

    fn bytes(values: &[f64]) -> Vec<u8> {
        values.iter().flat_map(|x| x.to_ne_bytes()).collect()
    }
    fn padded(offset: usize, data: &[u8]) -> Vec<u8> {
        let mut buf = vec![0; offset];
        buf.extend(data);
        buf.push(0);
        buf
    }
    #[test]
    fn every_field_accepts_sub_binaries_and_rejects_partial_records() {
        let head = [0., 100., 100., 1., 0., 0., 0., 1., 0., 0., 0., 1.];
        let samples = [0.000001, 0.000002, 0.000003].repeat(6);
        let mut h = bytes(&head);
        h.extend(bytes(&[0., 100.]));
        h.extend(bytes(&samples));
        let c = bytes(&samples);
        let d = bytes(&[
            0., 32., -32., 0., 0., 0., 0., 0., 0., 0., 86400., 32., -32., 0., 0., 0., 0., 0., 0.,
            0.,
        ]);
        let f = bytes(&[0.1, 0.2, 0.3, 0.4, 0.5]);
        let l: Vec<_> = [0i64, 32, 32]
            .into_iter()
            .flat_map(i64::to_ne_bytes)
            .collect();
        let entries = [Leap::new(0, 32).unwrap()];
        let publication = Leaps::new(Records::new(&entries)).unwrap();
        let knots = [[0.000001, 0.000002, 0.000003]; 6];
        let grid = Grid {
            first_tt_s: 0.,
            step_s: 100.,
            samples: Records::new(&knots),
        };
        let rows = [0., 86400.]
            .map(|utc| DailyRow::new(utc, 32., -32., [0.; 2], [0.; 2], Policy::default()));
        let typed = Table::new(
            Pole {
                grid,
                last_tt_s: 100.,
                bias: [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]],
            },
            Some(grid),
            Some(Days::new(Records::new(&rows)).unwrap()),
        )
        .unwrap();
        let epoch = Instant { sec: 10, fs: 0 };
        let expected = typed
            .resolve(epoch, Scale::Utc, None, &publication, Predicted::Accept)
            .unwrap();
        for offset in 0..8 {
            let storage = [&h, &c, &d, &f, &l].map(|v| padded(offset, v));
            let [h, c, d, f, l] = storage.each_ref().map(|v| &v[offset..v.len() - 1]);
            let decoded = table(h, c, d).unwrap();
            assert_eq!(
                decoded
                    .orientation(10.)
                    .unwrap()
                    .map(|r| r.map(f64::to_bits)),
                typed.orientation(10.).unwrap().map(|r| r.map(f64::to_bits))
            );
            assert_eq!(
                fixed(f),
                Some(Some(Eop {
                    ut1_minus_utc_s: 0.1,
                    x_pole_rad: 0.2,
                    y_pole_rad: 0.3,
                    dx_rad: 0.4,
                    dy_rad: 0.5
                }))
            );
            assert_eq!(
                decoded.resolve(
                    epoch,
                    Scale::Utc,
                    None,
                    &leaps(l).unwrap(),
                    Predicted::Accept
                ),
                Ok(expected)
            );
            for delta in [-1, 1] {
                let [hh, cc, dd, ff, ll] = storage
                    .each_ref()
                    .map(|v| &v[offset..(v.len() - 1).checked_add_signed(delta).unwrap()]);
                assert!(table(hh, c, d).is_none());
                assert!(table(h, cc, d).is_none());
                assert!(table(h, c, dd).is_none());
                assert!(fixed(ff).is_none());
                assert!(leaps(ll).is_none());
            }
        }
        assert!(table(&[], &c, &d).is_none());
        assert!(table(&h, &[], &d).is_none());
        assert!(table(&h, &c, &[]).is_some());
        assert!(table(&h[..95], &c, &d).is_none());
        assert!(table(&h[..96], &c, &d).is_some());
        for n in 97..h.len() {
            assert!(table(&h[..n], &c, &d).is_none())
        }
        assert_eq!(fixed(&[]), Some(None));
        assert!(leaps(&[]).is_some());
        assert!(leaps(&[0; 24000]).is_some());
        assert!(leaps(&[0; 24024]).is_none());
    }

    #[test]
    fn only_access_accepts_tdb() {
        assert_eq!(scale(3), None);
        assert_eq!(scale_with_tdb(3), Some(Scale::Tdb));
        assert_eq!(scale(4), None);
        assert_eq!(scale_with_tdb(4), None);
    }
}
