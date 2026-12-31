use crate::Error;

/// Half-open service interval. Runs are validated on input to assignment.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Segment {
    pub start_s: f64,
    pub end_s: f64,
    pub rate_bps: f64,
    pub light_s: f64,
}
pub(crate) fn validate(rows: &[Segment]) -> Result<(), Error> {
    let mut last = f64::NEG_INFINITY;
    for &Segment {
        start_s,
        end_s,
        rate_bps,
        light_s,
    } in rows
    {
        if ![start_s, end_s, rate_bps, light_s]
            .into_iter()
            .all(f64::is_finite)
            || start_s < last
            || start_s >= end_s
            || rate_bps <= 0.
            || light_s < 0.
        {
            return Err(Error::InvalidSegment);
        }
        last = end_s;
    }
    Ok(())
}

/// Merge ordered (start seconds, end seconds, bits/s) intervals with geometry.
/// Include both interpolation brackets, even outside an off-grid interval.
pub fn light_bounds(
    rows: &[(f64, f64, f64)],
    times_s: &[f64],
    light_s: &[f64],
) -> Result<Vec<Segment>, Error> {
    if times_s.len() != light_s.len()
        || times_s.windows(2).any(|t| t[0] >= t[1])
        || times_s.iter().any(|t| !t.is_finite())
        || light_s.iter().any(|l| !l.is_finite() || *l < 0.)
    {
        return Err(Error::InvalidGrid);
    }
    let mut out = Vec::with_capacity(rows.len());
    merge_ordered(
        rows,
        times_s.len(),
        |i| times_s[i],
        |i| light_s[i],
        |s| out.push(s),
    )?;
    validate(&out)?;
    Ok(out)
}

/// Streaming merge for already ordered, disjoint service and strictly increasing
/// geometry. Both readers must cover 0..len. Only checks grid coverage, so a
/// caller can defer segment validation until supply. Discard output on error.
pub fn merge_ordered(
    rows: &[(f64, f64, f64)],
    len: usize,
    time: impl Fn(usize) -> f64,
    light: impl Fn(usize) -> f64,
    mut emit: impl FnMut(Segment),
) -> Result<(), Error> {
    if len == 0 {
        return Err(Error::InvalidGrid);
    }
    let mut j = 0;
    for &(start_s, end_s, rate_bps) in rows {
        if start_s < time(0) || end_s > time(len - 1) {
            return Err(Error::InvalidGrid);
        }
        while j + 1 < len && time(j + 1) <= start_s {
            j += 1
        }
        let mut light_s = light(j);
        while j + 1 < len && time(j) < end_s {
            j += 1;
            light_s = light_s.max(light(j));
        }
        j = j.saturating_sub(1);
        emit(Segment {
            start_s,
            end_s,
            rate_bps,
            light_s,
        });
    }
    Ok(())
}
