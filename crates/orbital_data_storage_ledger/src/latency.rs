use crate::{
    Error, Number as N,
    Number::{Float, Integer},
};
use orbital_data_storage_recorder::Quantity;
use std::collections::BTreeSet;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Latency {
    pub known_bit: N,
    pub min_s: N,
    pub max_s: N,
    pub mean_s: N,
    pub p50_s: N,
    pub p90_s: N,
    pub p99_s: N,
}

#[derive(Clone, Copy)]
pub(crate) struct Range {
    low: N,
    high: N,
    mass: N,
}

impl Range {
    pub fn new(a: N, b: N, mass: N) -> Self {
        Self {
            low: a.min(b),
            high: a.max(b),
            mass,
        }
    }
}

// Sum bounded mass fractions in delivery order supplied by the caller.
// A point mass contributes to the closed CDF but not its left limit.
fn cdf(ranges: &[Range], x: N, inclusive: bool) -> Result<N, Error> {
    let mut sum = Float(0.);
    for &Range { low, high, mass } in ranges {
        if low == high && low == x && !inclusive {
            continue;
        }
        if x >= high {
            sum = sum.add(mass)?;
        } else if x > low {
            sum = sum.add(mass.mul(x.sub(low)?.div(high.sub(low)?)?)?)?;
        }
    }
    Ok(sum)
}

fn quantile(edges: &[N], ranges: &[Range], target: N) -> Result<N, Error> {
    let (mut l, mut r) = (0, edges.len() - 1);
    while l < r {
        let m = l + (r - l) / 2;
        if cdf(ranges, edges[m], true)? >= target {
            r = m;
        } else {
            l = m + 1;
        }
    }
    let high = edges[l];
    if l == 0 {
        return Ok(high);
    }
    let low = edges[l - 1];
    let lower = cdf(ranges, low, true)?;
    let upper = cdf(ranges, high, false)?;
    if target >= upper {
        return Ok(high);
    }
    let fraction = target.sub(lower)?.div(upper.sub(lower)?)?;
    low.add(high.sub(low)?.mul(fraction)?)
}

pub(crate) fn summary(ranges: &[Range]) -> Result<Option<Latency>, Error> {
    if ranges.is_empty() {
        return Ok(None);
    }
    let mut seen = BTreeSet::new();
    let mut edges = Vec::new();
    let (mut total, mut moment) = (Integer(0), Integer(0));
    for &Range { low, high, mass } in ranges {
        for x in [low, high] {
            if seen.insert(x.key()) {
                edges.push(x);
            }
        }
        total = total.add(mass)?;
        moment = moment.add(mass.mul(low.add(high)?)?.div(Integer(2))?)?;
    }
    // Deduplicate by representation before stable numeric sorting.
    edges.sort_by(|a, b| a.partial_cmp(b).expect("validated finite delay"));
    let percentile = |p| quantile(&edges, ranges, Float(p).mul(total)?);
    Ok(Some(Latency {
        known_bit: total,
        min_s: edges[0],
        max_s: edges[edges.len() - 1],
        mean_s: moment.div(total)?,
        p50_s: percentile(0.5)?,
        p90_s: percentile(0.9)?,
        p99_s: percentile(0.99)?,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn point_masses_and_linear_ranges() {
        let ranges = [
            Range::new(Integer(1), Integer(1), Integer(1)),
            Range::new(Integer(3), Integer(1), Integer(1)),
        ];
        let l = summary(&ranges).unwrap().unwrap();
        assert_eq!(l.known_bit.key(), Integer(2).key());
        assert_eq!(l.mean_s, Float(1.5));
        assert_eq!(l.p50_s, Integer(1));
        assert_eq!(l.p90_s, Float(2.6));
        assert_eq!(l.p99_s, Float(2.96));
    }
}
