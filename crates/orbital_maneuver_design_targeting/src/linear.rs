//! Column-pivoted modified Gram-Schmidt with a second orthogonalization pass.
use crate::{checked, Error, Status};

pub(super) fn dot(a: &[f64], b: &[f64]) -> f64 {
    a.iter().zip(b).fold(0.0, |s, (x, y)| s + x * y)
}

pub(super) struct Solution {
    pub delta: Vec<f64>,
    pub ratio: f64,
    pub rank: usize,
}

// Factor A for least squares or Aᵀ for the minimum-norm solution.
// Retain original indices in the work columns and R, including through ties.
pub(super) fn solve(
    a: &[Vec<f64>],
    b: &[f64],
    free: &[usize],
) -> Result<Result<Solution, Status>, Error> {
    let wide = free.len() > a.len();
    let mut cols: Vec<Vec<f64>> = if wide {
        a.iter()
            .map(|row| free.iter().map(|&j| row[j]).collect())
            .collect()
    } else {
        free.iter()
            .map(|&j| a.iter().map(|row| row[j]).collect())
            .collect()
    };
    let rank = cols.len();
    let mut remaining: Vec<_> = (0..rank).collect();
    let mut order = Vec::with_capacity(rank);
    let mut r = vec![vec![0.0; rank]; rank];
    let mut largest = 0.0_f64;
    let mut smallest = f64::INFINITY;
    let mut floor = 0.0;
    for (k, row) in r.iter_mut().enumerate() {
        let (mut pivot, mut d) = (0, 0.0);
        for (pos, &j) in remaining.iter().enumerate() {
            let norm = checked(dot(&cols[j], &cols[j]).sqrt())?;
            if norm > d {
                (pivot, d) = (pos, norm);
            }
        }
        if k == 0 {
            floor = d * 1e-12;
        }
        if d <= floor {
            let controls = if wide {
                free.to_vec()
            } else {
                remaining.iter().map(|&j| free[j]).collect()
            };
            return Ok(Err(Status::RankDeficient { rank: k, controls }));
        }
        largest = largest.max(d);
        smallest = smallest.min(d);
        let i = remaining.remove(pivot);
        order.push(i);
        row[i] = d;
        let mut u = std::mem::take(&mut cols[i]);
        for x in &mut u {
            *x /= d;
        }
        for &j in &remaining {
            let c = &mut cols[j];
            for _ in 0..2 {
                let s = dot(c, &u);
                for (x, y) in c.iter_mut().zip(&u) {
                    *x -= s * y;
                }
                row[j] += s;
            }
        }
        cols[i] = u;
    }

    let mut delta = vec![0.0; free.len()];
    if wide {
        // Rᵀ y = Pᵀ b, then x = Q y.
        let mut y = vec![0.0; rank];
        for (k, &i) in order.iter().enumerate() {
            let sum = (0..k).fold(0.0, |s, j| s + r[j][i] * y[j]);
            y[k] = checked((b[i] - sum) / r[k][i])?;
        }
        for (k, &i) in order.iter().enumerate() {
            for (x, q) in delta.iter_mut().zip(&cols[i]) {
                *x += q * y[k];
            }
        }
    } else {
        for (k, &i) in order.iter().enumerate().rev() {
            let sum = order[k + 1..]
                .iter()
                .fold(0.0, |s, &j| s + r[k][j] * delta[j]);
            delta[i] = checked((dot(&cols[i], b) - sum) / r[k][i])?;
        }
    }
    Ok(Ok(Solution {
        delta,
        ratio: smallest / largest,
        rank,
    }))
}
