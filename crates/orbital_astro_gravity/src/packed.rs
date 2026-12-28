//! Borrow prepared native-endian binary64 words, without alignment or copies.
//! Dimensions D and M are **after** differentiation (+1 for acceleration,
//! +2 for partials). Both interfaces accept 0 ≤ M ≤ D ≤ 362.
//!
//! For each order `m = 0..=M`, store one multiplier for the next sectoral
//! seed, then rows `n = m..=D`. Each row contains the z and squared-radius
//! recurrence multipliers followed by consecutive scaled cosine/sine pairs
//! in output order. See [crate] for the scaling. The sectoral multiplier is
//! √((2m+3)/(2m+2)), times √2 at m=0. With t = n²−m², the two row factors
//! for n > m are √((4n²−1)/t) and √((2n+1)((n−1)²−m²)/((2n−3)t)).
//!
//! The two multipliers at n=m and the last column's seed multiplier are
//! unused. Their bits are unconstrained. The caller is responsible for
//! coefficient values, normalization and layout. Calls check dimensions,
//! byte length, radius, position and finite results without scanning the
//! table a second time. These bytes are local to the host's byte order.
use crate::{Error, MAX_DEGREE};

/// Channel set of a single packed table.
#[derive(Clone, Copy)]
pub enum Layout {
    Acceleration,
    Partials,
}

impl Layout {
    /// Exact byte count. Reject invalid dimensions before size arithmetic.
    pub fn packed_len(self, degree: usize, order: usize) -> Result<usize, Error> {
        if degree > MAX_DEGREE + 2 {
            return Err(Error::Degree);
        }
        if order > degree {
            return Err(Error::Order);
        }
        let channels = match self {
            Self::Acceleration => 3,
            Self::Partials => 8,
        };
        let rows = (order + 1) * (2 * (degree + 1) - order) / 2;
        Ok((order + 1 + rows * (2 + 2 * channels)) * 8)
    }
}

/// Body-fixed ax, ay, az in km/s². Radius and position are in km.
pub fn acceleration(
    block: &[u8],
    degree: usize,
    order: usize,
    radius: f64,
    pos: [f64; 3],
) -> Result<[f64; 3], Error> {
    evaluate(block, degree, order, radius, pos)
}

/// Body-fixed ax, ay, az (km/s²), xx, xy, xz, yy, yz (s⁻²).
/// Radius and position are in km. Recover zz as -xx - yy.
pub fn partials(
    block: &[u8],
    degree: usize,
    order: usize,
    radius: f64,
    pos: [f64; 3],
) -> Result<[f64; 8], Error> {
    evaluate(block, degree, order, radius, pos)
}

fn evaluate<const N: usize>(
    block: &[u8],
    degree: usize,
    order: usize,
    radius: f64,
    [x, y, z]: [f64; 3],
) -> Result<[f64; N], Error> {
    let layout = if N == 3 {
        Layout::Acceleration
    } else {
        Layout::Partials
    };
    let expected = layout.packed_len(degree, order)?;
    if block.len() != expected {
        return Err(Error::Length {
            expected,
            actual: block.len(),
        });
    }
    if !radius.is_finite() || radius <= 0. {
        return Err(Error::Constant);
    }
    let r2 = x * x + y * y + z * z;
    if !r2.is_finite() || r2 <= 0. {
        return Err(Error::Position);
    }
    let k = radius / r2;
    let (x, y, z, q) = (x * k, y * k, z * k, radius * k);
    // The exact length above covers one seed per column and 2+2N words per row.
    let mut bytes = block.as_chunks::<8>().0.iter();
    let mut scalar = || f64::from_ne_bytes(*bytes.next().unwrap());
    let mut seed = (radius / r2.sqrt(), 0.);
    let mut sums = [0.; N];
    for m in 0..=order {
        let diagonal = scalar();
        let mut prev = (0., 0.);
        let mut value = seed;
        for n in m..=degree {
            let az = scalar() * z;
            let bq = scalar() * q;
            if n != m {
                let v = (az * value.0 - bq * prev.0, az * value.1 - bq * prev.1);
                prev = value;
                value = v;
            }
            for sum in &mut sums {
                *sum += scalar() * value.0;
                *sum += scalar() * value.1;
            }
        }
        seed = (
            diagonal * (x * seed.0 - y * seed.1),
            diagonal * (x * seed.1 + y * seed.0),
        );
    }
    if !sums.iter().all(|v| v.is_finite()) {
        return Err(Error::NonFinite);
    }
    Ok(sums)
}
