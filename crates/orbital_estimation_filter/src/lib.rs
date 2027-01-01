//! Square-root measurement updates for ground orbit determination.
//!
//! All arrays are row-major binary64. The caller supplies a prior at the
//! observation epoch, residual (observed minus predicted) in the model's
//! local chart and compatible units for every row. No propagation, wrapping,
//! callbacks or implicit state. Use one [Workspace] per concurrent caller.

use std::fmt;

/// A single prepared observation. Dimensions n, m and p are positive.
#[derive(Clone, Copy, Debug)]
pub struct Input<'a> {
    /// Prior mean, length n, including parameters and any cloned coordinates.
    pub state: &'a [f64],
    /// Prior square root L (n × p). May be rectangular and rank deficient.
    pub factor: &'a [f64],
    pub columns: usize,
    /// Length m.
    pub residual: &'a [f64],
    pub projection: Projection<'a>,
    /// Optional reporting transform T (k × m), independent of the gate.
    pub raw_transform: Option<&'a [f64]>,
    /// Edit only when squared Mahalanobis distance strictly exceeds this value.
    pub threshold: Option<f64>,
}

#[derive(Clone, Copy, Debug)]
pub enum Projection<'a> {
    /// H (m × n) and measurement noise root, lower rows through the diagonal.
    Design {
        h: &'a [f64],
        noise_lower: &'a [f64],
    },
    /// Already projected columns (m × p) and dense noise (m × q),
    /// including any additional curvature columns.
    Projected {
        projected: &'a [f64],
        noise: &'a [f64],
    },
}

#[derive(Debug, PartialEq)]
pub struct Innovation {
    /// Unwhitened residual in these axes.
    pub residual: Vec<f64>,
    pub white: Vec<f64>,
    /// Lower rows through the diagonal.
    pub lower: Vec<f64>,
    /// Dense square diagnostic covariance.
    pub covariance: Vec<f64>,
}

#[derive(Debug, PartialEq)]
pub enum Decision {
    /// The input prior remains current, including its original shape.
    Edited,
    /// Corrected mean and dense n × n lower factor.
    Accepted { state: Vec<f64>, factor: Vec<f64> },
}

#[derive(Debug, PartialEq)]
pub struct Update {
    pub decision: Decision,
    pub nis: f64,
    pub innovation: Innovation,
    pub raw: Option<Innovation>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stage {
    Projection,
    Joint,
    Whitening,
    Distance,
    Covariance,
    Posterior,
    Raw,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Error {
    Dimensions,
    NonFinite,
    SingularInnovation,
    Overflow(Stage),
}
impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Dimensions => f.write_str("invalid filter dimensions"),
            Self::NonFinite => f.write_str("non-finite filter input"),
            Self::SingularInnovation => f.write_str("zero innovation pivot"),
            Self::Overflow(stage) => write!(f, "arithmetic overflow in {stage:?}"),
        }
    }
}
impl std::error::Error for Error {}

#[derive(Debug, PartialEq, Eq)]
pub struct ReplayError {
    /// Zero-based position of the first failed observation.
    pub index: usize,
    pub cause: Error,
}
impl fmt::Display for ReplayError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "update {}: {}", self.index, self.cause)
    }
}
impl std::error::Error for ReplayError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(&self.cause)
    }
}

fn finite(x: f64, stage: Stage) -> Result<f64, Error> {
    if x.is_finite() {
        Ok(x)
    } else {
        Err(Error::Overflow(stage))
    }
}

fn dot(a: &[f64], b: &[f64]) -> f64 {
    debug_assert_eq!(a.len(), b.len());
    a.iter().zip(b).fold(0.0, |s, (x, y)| s + x * y)
}

// Householder QR of Aᵀ, operating on contiguous rows of A. Each completed
// column of L replaces the corresponding column of A. Preserve the ground
// unscaled norm, sign choice, zero-column skip and separate products/sums.
fn lower(a: &mut [f64], width: usize, stage: Stage) -> Result<(), Error> {
    for i in 0..a.len() / width {
        let (done, rest) = a.split_at_mut((i + 1) * width);
        let v = &mut done[i * width + i..];
        let norm = finite(dot(v, v).sqrt(), stage)?;
        let diagonal = if v[0] >= 0.0 { -norm } else { norm };
        if norm != 0.0 {
            let divisor = finite(v[0] - diagonal, stage)?;
            v[0] = 1.0;
            for x in &mut v[1..] {
                *x /= divisor;
            }
            let beta = 2.0 / dot(v, v);
            for row in rest.chunks_exact_mut(width) {
                let y = &mut row[i..];
                let weight = beta * dot(v, y);
                for (b, t) in y.iter_mut().zip(v.iter()) {
                    *b -= weight * t;
                }
                finite(y[0], stage)?;
                if diagonal < 0.0 {
                    y[0] = -y[0];
                }
            }
        } else {
            // A skipped reflection still commits this column to the lower
            // factor. Check it even if an edit will discard the posterior.
            // Elsewhere a non-finite tail reaches a checked norm or poisons
            // the next reflector weight and its checked leading entry.
            for row in rest.chunks_exact(width) {
                finite(row[i], stage)?;
            }
        }
        v.fill(0.0);
        v[0] = if diagonal < 0.0 { -diagonal } else { diagonal };
    }
    Ok(())
}

fn whiten(a: &[f64], width: usize, residual: &[f64], stage: Stage) -> Result<Vec<f64>, Error> {
    let m = residual.len();
    let mut white = Vec::with_capacity(m);
    for (i, row) in a.chunks_exact(width).take(m).enumerate() {
        if row[i] <= 0.0 {
            return Err(Error::SingularInnovation);
        }
        white.push(finite(
            (residual[i] - dot(&row[..i], &white)) / row[i],
            stage,
        )?);
    }
    Ok(white)
}

fn diagnostics(
    a: &[f64],
    width: usize,
    m: usize,
    stage: Stage,
) -> Result<(Vec<f64>, Vec<f64>), Error> {
    let mut packed = Vec::with_capacity(m * (m + 1) / 2);
    let mut covariance = Vec::with_capacity(m * m);
    for (i, row) in a.chunks_exact(width).take(m).enumerate() {
        packed.extend_from_slice(&row[..=i]);
    }
    for x in a.chunks_exact(width).take(m) {
        for y in a.chunks_exact(width).take(m) {
            covariance.push(finite(dot(&x[..m], &y[..m]), stage)?);
        }
    }
    Ok((packed, covariance))
}

fn product(row: &[f64], matrix: &[f64], width: usize, j: usize) -> f64 {
    row.iter()
        .zip(matrix.chunks_exact(width))
        .fold(0.0, |s, (x, y)| s + x * y[j])
}

fn raw_axes(t: &[f64], a: &[f64], width: usize, r: &[f64]) -> Result<Innovation, Error> {
    let m = r.len();
    let k = t.len() / m;
    let stride = m.max(k);
    let mut raw = vec![0.0; k * stride];
    let mut residual = Vec::with_capacity(k);
    for (row, out) in t.chunks_exact(m).zip(raw.chunks_exact_mut(stride)) {
        for (j, x) in out[..m].iter_mut().enumerate() {
            *x = finite(product(row, a, width, j), Stage::Raw)?;
        }
        residual.push(finite(dot(row, r), Stage::Raw)?);
    }
    lower(&mut raw, stride, Stage::Raw)?;
    let (lower, covariance) = diagnostics(&raw, stride, k, Stage::Raw)?;
    let white = whiten(&raw, stride, &residual, Stage::Raw)?;
    Ok(Innovation {
        residual,
        white,
        lower,
        covariance,
    })
}

fn shape(valid: bool) -> Result<(), Error> {
    if valid {
        Ok(())
    } else {
        Err(Error::Dimensions)
    }
}

fn check(values: &[f64]) -> Result<(), Error> {
    if values.iter().all(|x| x.is_finite()) {
        Ok(())
    } else {
        Err(Error::NonFinite)
    }
}

/// Reuses the largest joint array seen so far. No previous estimate is retained as input.
#[derive(Default)]
pub struct Workspace {
    joint: Vec<f64>,
}

impl Workspace {
    /// Replay independent prepared inputs in order. Each carries its own prior.
    pub fn replay(&mut self, inputs: &[Input<'_>]) -> Result<Vec<Update>, ReplayError> {
        inputs
            .iter()
            .enumerate()
            .map(|(index, &item)| {
                self.update(item)
                    .map_err(|cause| ReplayError { index, cause })
            })
            .collect()
    }

    /// Factor [noise, projection; 0, L], padding narrow arrays with zeros.
    /// Compute the complete joint factor before applying the edit test.
    pub fn update(&mut self, input: Input<'_>) -> Result<Update, Error> {
        let Input {
            state,
            factor,
            columns: p,
            residual,
            projection,
            raw_transform,
            threshold,
        } = input;
        let (n, m) = (state.len(), residual.len());
        shape(n > 0 && m > 0 && p > 0 && n.checked_mul(p) == Some(factor.len()))?;
        let (q, h, noise) = match projection {
            Projection::Design { h, noise_lower } => {
                shape(
                    m.checked_mul(n) == Some(h.len())
                        && m.checked_mul(m + 1).map(|v| v / 2) == Some(noise_lower.len()),
                )?;
                (m, h, noise_lower)
            }
            Projection::Projected { projected, noise } => {
                shape(m.checked_mul(p) == Some(projected.len()) && noise.len() % m == 0)?;
                (noise.len() / m, projected, noise)
            }
        };
        for values in [state, factor, residual, h, noise] {
            check(values)?
        }
        if let Some(t) = raw_transform {
            shape(!t.is_empty() && t.len() % m == 0)?;
            let k = t.len() / m;
            shape(
                k.checked_mul(k)
                    .is_some_and(|v| v <= isize::MAX as usize / 8),
            )?;
            check(t)?;
        }
        if threshold.is_some_and(|x| !x.is_finite()) {
            return Err(Error::NonFinite);
        }
        let rows = m + n;
        let width = rows.max(q + p);
        let size = rows.checked_mul(width).ok_or(Error::Dimensions)?;
        let a = &mut self.joint;
        a.clear();
        a.try_reserve(size).map_err(|_| Error::Dimensions)?;
        a.resize(size, 0.0);
        for (i, row) in a.chunks_exact_mut(width).take(m).enumerate() {
            match projection {
                Projection::Design { .. } => {
                    let start = i * (i + 1) / 2;
                    row[..=i].copy_from_slice(&noise[start..=start + i]);
                    for (j, x) in row[q..q + p].iter_mut().enumerate() {
                        *x = finite(
                            product(&h[i * n..(i + 1) * n], factor, p, j),
                            Stage::Projection,
                        )?;
                    }
                }
                Projection::Projected { .. } => {
                    row[..q].copy_from_slice(&noise[i * q..(i + 1) * q]);
                    row[q..q + p].copy_from_slice(&h[i * p..(i + 1) * p]);
                }
            }
        }
        for (row, l) in a
            .chunks_exact_mut(width)
            .skip(m)
            .zip(factor.chunks_exact(p))
        {
            row[q..q + p].copy_from_slice(l);
        }
        lower(a, width, Stage::Joint)?;
        let white = whiten(a, width, residual, Stage::Whitening)?;
        let nis = finite(dot(&white, &white), Stage::Distance)?;
        let (lower, covariance) = diagnostics(a, width, m, Stage::Covariance)?;
        let innovation = Innovation {
            residual: residual.to_vec(),
            white,
            lower,
            covariance,
        };
        let w = &innovation.white;
        let decision = if threshold.is_some_and(|limit| nis > limit) {
            Decision::Edited
        } else {
            let mut mean = Vec::with_capacity(n);
            let mut root = Vec::with_capacity(n * n);
            for (x, row) in state.iter().zip(a.chunks_exact(width).skip(m)) {
                mean.push(finite(x + dot(&row[..m], w), Stage::Posterior)?);
                root.extend_from_slice(&row[m..rows]);
            }
            Decision::Accepted {
                state: mean,
                factor: root,
            }
        };
        let raw = raw_transform
            .map(|t| raw_axes(t, a, width, residual))
            .transpose()?;
        Ok(Update {
            decision,
            nis,
            innovation,
            raw,
        })
    }
}

#[cfg(test)]
const _: fn() = || {
    fn check<T: core::error::Error>() {}
    check::<Error>();
    check::<ReplayError>();
};
