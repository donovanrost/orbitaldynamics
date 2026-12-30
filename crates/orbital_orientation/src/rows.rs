type Record<const N: usize> = [[u8; 8]; N];

// A BEAM sub-binary can start on any byte. Headers and implicit-grid
// samples have no time column and never support a binary search.
pub(super) struct Rows<'a, const N: usize> {
    records: &'a [Record<N>],
}

impl<'a, const N: usize> Rows<'a, N> {
    pub(super) fn new(bytes: &'a [u8], min: usize) -> Option<Self> {
        if N == 0 {
            return None;
        }
        // SAFETY: nested u8 arrays have alignment one, no padding and accept all bit patterns.
        let (prefix, rows, rest) = unsafe { bytes.align_to::<Record<N>>() };
        (prefix.is_empty() && rest.is_empty() && rows.len() >= min.max(1))
            .then_some(Self { records: rows })
    }

    pub(super) fn row(&self, i: usize) -> Option<[f64; N]> {
        let row = self.records.get(i)?.map(f64::from_ne_bytes);
        row.iter().all(|x| x.is_finite()).then_some(row)
    }

    pub(super) fn knots(&self, k: usize) -> Option<&[Record<N>]> {
        self.records.get(k..k.checked_add(6)?)
    }
}

fn epoch<const N: usize>(row: &Record<N>) -> f64 {
    f64::from_ne_bytes(row[0])
}

/// Borrowed records of N native-endian f64s. Column zero holds finite,
/// strictly increasing times in a single caller-defined coordinate.
pub struct TimeRows<'a, const N: usize> {
    rows: Rows<'a, N>,
}

impl<'a, const N: usize> TimeRows<'a, N> {
    /// Check the width, at least max(min, 1) complete records and every
    /// time key once. Other fields are checked when read by [Self::row].
    pub fn new(bytes: &'a [u8], min: usize) -> Option<Self> {
        let rows = Rows::new(bytes, min)?;
        let mut previous = f64::NEG_INFINITY;
        for row in rows.records {
            let t = epoch(row);
            if !t.is_finite() || t <= previous {
                return None;
            }
            previous = t;
        }
        Some(Self { rows })
    }

    /// Skip only the ordering scan for immutable Sun or anchor rows from
    /// Orbital.Astro.Trajectory.prepare. The producer must have verified
    /// every packed time is finite and strictly increasing. Forged handles
    /// can give meaningless brackets. Use [Self::new] for independent data.
    pub fn from_prevalidated_times(bytes: &'a [u8], min: usize) -> Option<Self> {
        Some(Self {
            rows: Rows::new(bytes, min)?,
        })
    }

    pub fn count(&self) -> usize {
        self.rows.records.len()
    }

    /// Panics if i is outside the table.
    pub fn time(&self, i: usize) -> f64 {
        epoch(&self.rows.records[i])
    }

    /// Return a complete finite record, or None for a missing or invalid row.
    pub fn row(&self, i: usize) -> Option<[f64; N]> {
        self.rows.row(i)
    }

    /// Find i with time(i) ≤ t < time(i + 1), including an exact hit on
    /// the final record. Nonfinite and out-of-span queries return None.
    pub fn preceding(&self, t: f64) -> Option<usize> {
        let i = self
            .rows
            .records
            .partition_point(|r| epoch(r) <= t)
            .checked_sub(1)?;
        let end = if i + 1 == self.count() {
            t == self.time(i)
        } else {
            t < self.time(i + 1)
        };
        (end && self.time(i) <= t).then_some(i)
    }
}

fn tai(row: &Record<10>) -> f64 {
    epoch(row) + f64::from_ne_bytes(row[1])
}

pub(super) struct Days<'a>(TimeRows<'a, 10>);

impl<'a> Days<'a> {
    pub(super) fn new(bytes: &'a [u8]) -> Option<Self> {
        let rows = Rows::new(bytes, 1)?;
        let mut utc = f64::NEG_INFINITY;
        let mut atomic = f64::NEG_INFINITY;
        for row in rows.records {
            let u = epoch(row);
            let t = tai(row);
            if !u.is_finite() || u <= utc || !t.is_finite() || t <= atomic {
                return None;
            }
            utc = u;
            atomic = t;
        }
        Some(Self(TimeRows { rows }))
    }

    pub(super) fn from_prevalidated_days(bytes: &'a [u8]) -> Option<Self> {
        Some(Self(TimeRows {
            rows: Rows::new(bytes, 1)?,
        }))
    }

    pub(super) fn utc_preceding(&self, t: f64) -> Option<usize> {
        self.0.preceding(t)
    }

    // Split seconds choose the row. The fractional part distinguishes a
    // final node from a query beyond it in Table::daily.
    pub(super) fn tai_preceding(&self, sec: i64) -> Option<usize> {
        self.0
            .rows
            .records
            .partition_point(|r| tai(r) <= sec as f64)
            .checked_sub(1)
    }

    pub(super) fn count(&self) -> usize {
        self.0.count()
    }
    pub(super) fn row(&self, i: usize) -> Option<[f64; 10]> {
        self.0.row(i)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn packed<const N: usize>(keys: &[f64]) -> Vec<u8> {
        keys.iter()
            .flat_map(|&t| {
                let mut row = [0.; N];
                row[0] = t;
                row.into_iter().flat_map(f64::to_ne_bytes)
            })
            .collect()
    }

    fn check_layout_and_order<const N: usize>(valid: impl Fn(&[u8]) -> bool) {
        let mut data = packed::<N>(&[1., 2., 3.]);
        assert!(valid(&data));
        assert!(!valid(&[]));
        assert!(!valid(&data[..data.len() - 1]));
        data.push(0);
        assert!(!valid(&data));
        for t in [1., 2., -1.] {
            assert!(!valid(&packed::<N>(&[1., 2., t])));
        }
        for i in 0..3 {
            for bad in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
                let mut keys = [1., 2., 3.];
                keys[i] = bad;
                assert!(!valid(&packed::<N>(&keys)));
            }
        }
    }

    #[test]
    fn searchable_records_require_complete_ordered_keys() {
        check_layout_and_order::<4>(|b| TimeRows::<4>::new(b, 2).is_some());
        check_layout_and_order::<7>(|b| TimeRows::<7>::new(b, 2).is_some());
        check_layout_and_order::<10>(|b| Days::new(b).is_some());
        assert!(TimeRows::<0>::new(&[], 0).is_none());
        assert!(TimeRows::<4>::new(&[], 0).is_none());
        assert!(TimeRows::<4>::new(&[0; 32], 2).is_none());
        assert!(TimeRows::<7>::new(&[0; 56], 2).is_none());
        assert!(TimeRows::<1>::new(&packed::<1>(&[-0., 0.]), 1).is_none());
    }

    #[test]
    fn days_need_finite_strictly_increasing_utc_and_tai_keys() {
        for (utc, offset) in [
            (1., -1.),
            (1., -2.),
            (1e308, 1e308),
            (0., 1.),
            (-1., 2.),
            (1., f64::NAN),
            (1., f64::INFINITY),
            (1., f64::NEG_INFINITY),
        ] {
            let mut data = packed::<10>(&[0., utc]);
            data[88..96].copy_from_slice(&f64::to_ne_bytes(offset));
            assert!(Days::new(&data).is_none());
        }
    }

    #[test]
    fn closed_span_and_adjacent_queries() {
        let keys = [800000000., 800000060., 800000120.];
        let data = packed::<4>(&keys);
        let rows = TimeRows::<4>::new(&data, 2).unwrap();
        for (i, t) in keys.into_iter().enumerate() {
            let before = f64::from_bits(t.to_bits() - 1);
            let after = f64::from_bits(t.to_bits() + 1);
            assert_eq!(rows.preceding(before), i.checked_sub(1));
            assert_eq!(rows.preceding(t), Some(i));
            assert_eq!(rows.preceding(after), (i < 2).then_some(i));
        }
        for t in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
            assert_eq!(rows.preceding(t), None);
        }
        let data = packed::<1>(&[0., f64::INFINITY]);
        let single = TimeRows::<2>::new(&data, 1).unwrap();
        assert_eq!(single.preceding(-0.), Some(0));
        assert_eq!(single.row(0), None);
    }
}
