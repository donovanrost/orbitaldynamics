//! Continuous nested switch location on a trial's dense extension.
//! Times are elapsed seconds. Match the scalar Chandrupatla refinement,
//! including its final midpoint evaluation and resolution failures.
use crate::Error;

type Point = (f64, f64);
const TOLERANCE: f64 = 1e-6;
const ITERATIONS: u32 = 64;

#[derive(Debug, Clone, PartialEq)]
pub enum ContactError {
    NotBracketed,
    EpochResolution,
    NotConverged { iterations: u32, remaining_s: f64 },
}

impl core::fmt::Display for ContactError {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::NotBracketed => f.write_str("contact root not bracketed"),
            Self::EpochResolution => f.write_str("insufficient epoch resolution"),
            Self::NotConverged {
                iterations,
                remaining_s,
            } => write!(
                f,
                "contact unresolved after {iterations} iterations ({remaining_s} s left)"
            ),
        }
    }
}

impl core::error::Error for ContactError {}

fn fraction((x, g): Point, (y, h): Point, (z, k): Point) -> f64 {
    if h != k && g != k {
        let xi = (x - y) / (z - y);
        let phi = (g - h) / (k - h);
        if xi > 0. && xi < 1. && phi > 1. - (1. - xi).sqrt() && phi < xi.sqrt() {
            return g / (g - h) * k / (k - h) + (z - x) / (y - x) * g / (g - k) * h / (h - k);
        }
    }
    0.5
}

fn solve<E>(
    f: impl Fn(f64) -> Result<f64, Error<E>>,
    mut a: Point,
    mut b: Point,
) -> Result<f64, Error<E>> {
    if a.1 == 0. {
        return Ok(a.0);
    }
    if b.1 == 0. {
        return Ok(b.0);
    }
    if (a.1 < 0.) == (b.1 < 0.) {
        return Err(Error::Contact(ContactError::NotBracketed));
    }
    let mut step: f64 = 0.5;
    for n in 0..=ITERATIONS {
        let (x, g) = a;
        let width = (b.0 - x).abs();
        let mid = x + (b.0 - x) / 2.;
        if mid == x || mid == b.0 {
            return Err(Error::Contact(ContactError::EpochResolution));
        }
        if width <= TOLERANCE {
            f(mid)?;
            return Ok(mid);
        }
        if n == ITERATIONS {
            return Err(Error::Contact(ContactError::NotConverged {
                iterations: n,
                remaining_s: width,
            }));
        }
        let min = (TOLERANCE / (2. * width)).min(0.5);
        let t = x + (b.0 - x) * step.clamp(min, 1. - min);
        let t = if t == x || t == b.0 { mid } else { t };
        let v = f(t)?;
        if v == 0. {
            return Ok(t);
        }
        if (g < 0.) != (v < 0.) {
            std::mem::swap(&mut a, &mut b);
        }
        step = fraction((t, v), b, a);
        a = (t, v);
    }
    unreachable!()
}

// First negative sample, with the same left-before-right evaluation order.
fn interior<E>(
    f: impl Fn(f64) -> Result<f64, Error<E>>,
    mut a: f64,
    mut b: f64,
) -> Result<Option<Point>, Error<E>> {
    const GOLD: f64 = 0.6180339887498949;
    let at = |t| f(t).map(|v| (t, v));
    let mut l = at(b - GOLD * (b - a))?;
    let mut r = at(a + GOLD * (b - a))?;
    for _ in 0..32 {
        if l.1 < 0. {
            return Ok(Some(l));
        }
        if r.1 < 0. {
            return Ok(Some(r));
        }
        if l.1 < r.1 {
            b = r.0;
            r = l;
            l = at(b - GOLD * (b - a))?;
        } else {
            a = l.0;
            l = r;
            r = at(a + GOLD * (b - a))?;
        }
    }
    let best = if l.1 <= r.1 { l } else { r };
    Ok((best.1 < 0.).then_some(best))
}

#[derive(Clone, Copy)]
pub(super) enum Candidate {
    Crossing,
    Interior,
}

pub(super) fn candidates<E>(a: [f64; 3], b: [f64; 3]) -> Result<[Option<Candidate>; 3], Error<E>> {
    let mut result = [None; 3];
    for j in 0..3 {
        let product = a[j] * b[j];
        if !product.is_finite() {
            return Err(Error::NumericalOverflow);
        }
        if product < 0. {
            result[j] = Some(Candidate::Crossing);
        } else if j > 0
            && a[j] > 0.
            && b[j] > 0.
            && a[0].min(b[0]) <= 0.
            && a[3 - j].max(b[3 - j]) > 0.
            && (a[j] <= a[3 - j] || b[j] <= b[3 - j])
        {
            result[j] = Some(Candidate::Interior);
        }
    }
    Ok(result)
}

pub(super) fn first<E>(
    candidates: [Option<Candidate>; 3],
    (start, left): (f64, [f64; 3]),
    (end, right): (f64, [f64; 3]),
    evaluate: impl Fn(f64) -> Result<[f64; 3], Error<E>>,
) -> Result<Option<f64>, Error<E>> {
    let mut first = None;
    for (j, mode) in candidates.into_iter().enumerate() {
        let f = |t| evaluate(t).map(|m| m[j]);
        let bracket = match mode {
            None => continue,
            Some(Candidate::Crossing) => Some((end, right[j])),
            Some(Candidate::Interior) => interior(f, start, end)?,
        };
        if let Some(point) = bracket {
            let root = solve(f, (start, left[j]), point)?;
            if root > start + 1e-5 && root < end - 1e-5 {
                first = Some(root.min(first.unwrap_or(end)));
            }
        }
    }
    Ok(first)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn bracket_failures() {
        let f = |_: f64| Ok::<_, Error<()>>(1.);
        assert_eq!(
            solve(f, (0., 1.), (1., 2.)),
            Err(Error::Contact(ContactError::NotBracketed))
        );
        assert_eq!(
            solve(f, (1., -1.), (1f64.next_up(), 1.)),
            Err(Error::Contact(ContactError::EpochResolution))
        );
        assert!(matches!(
            solve(f, (0., -1.), (1e30, 1.)),
            Err(Error::Contact(ContactError::NotConverged {
                iterations: 64,
                ..
            }))
        ));
        assert_eq!(
            solve(|_| Err(Error::Force(7)), (0., -1.), (1e-7, 1.)),
            Err(Error::Force(7))
        );
    }
}
