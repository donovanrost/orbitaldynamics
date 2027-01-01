//! Block QR for the scaled augmented design. This is deliberately independent
//! of the sequential filter's positive-diagonal square-root factorization.
use super::{finite, Cause, Stage};

const BLOCK: usize = 64;

#[derive(Clone)]
pub(super) struct Factor {
    n: usize,
    // The first n rows are the padded upper trapezoid [R | z].
    data: Vec<f64>,
}

pub(super) fn dot(a: &[f64], b: &[f64]) -> f64 {
    a.iter().zip(b).fold(0., |s, (x, y)| s + x * y)
}

fn square(x: f64) -> f64 {
    // The ground Givens convention uses libm pow, which can round
    // differently from multiplication. Prevent constant-strength reduction.
    x.powf(std::hint::black_box(2.0))
}

impl Factor {
    pub(super) fn new(n: usize) -> Self {
        Self {
            n,
            data: vec![0.; n * (n + 1)],
        }
    }

    pub(super) fn add(&mut self, row: &[f64], scales: &[f64], b: f64) -> Result<(), Cause> {
        for (x, s) in row.iter().zip(scales) {
            self.data.push(finite(x * s, Stage::Scale)?);
        }
        self.data.push(b);
        if self.data.len() == (self.n + BLOCK) * (self.n + 1) {
            self.fold()?;
        }
        Ok(())
    }

    fn fold(&mut self) -> Result<(), Cause> {
        let w = self.n + 1;
        let a = &mut self.data;
        let mut v = Vec::with_capacity(self.n + BLOCK);
        for j in 0..self.n {
            v.clear();
            v.extend(a.chunks_exact(w).skip(j).map(|r| r[j]));
            let norm = finite(dot(&v, &v).sqrt(), Stage::Fold)?;
            let d = if v[0] >= 0. { -norm } else { norm };
            if norm != 0. {
                let denominator = finite(v[0] - d, Stage::Fold)?;
                v[0] = 1.;
                for x in &mut v[1..] {
                    *x /= denominator;
                }
                let beta = 2. / dot(&v, &v);
                for k in j + 1..w {
                    let weight = finite(
                        beta * a
                            .chunks_exact(w)
                            .skip(j)
                            .zip(&v)
                            .fold(0., |s, (r, x)| s + x * r[k]),
                        Stage::Fold,
                    )?;
                    for (r, x) in a.chunks_exact_mut(w).skip(j).zip(&v) {
                        r[k] = finite(r[k] - weight * x, Stage::Fold)?;
                    }
                }
            }
            a[j * w + j] = d;
            for r in a.chunks_exact_mut(w).take(self.n).skip(j + 1) {
                r[j] = 0.;
            }
        }
        a.truncate(self.n * w);
        Ok(())
    }

    pub(super) fn solve(&mut self) -> Result<(Vec<f64>, f64), Cause> {
        let w = self.n + 1;
        let (upper, tail) = self.data.split_at_mut(self.n * w);
        for row in tail.chunks_exact_mut(w) {
            for (i, r) in upper.chunks_exact_mut(w).enumerate() {
                let (d, x) = (r[i], row[i]);
                if x == 0. {
                    continue;
                }
                let scale = d.abs().max(x.abs());
                let hyp = finite(
                    scale * (square(d / scale) + square(x / scale)).sqrt(),
                    Stage::Tail,
                )?;
                let (c, s) = (d / hyp, x / hyp);
                r[i] = hyp;
                for k in i + 1..w {
                    let (a, b) = (r[k], row[k]);
                    r[k] = finite(c * a + s * b, Stage::Tail)?;
                    row[k] = finite(c * b - s * a, Stage::Tail)?;
                }
            }
        }
        let (mut lo, mut hi) = (f64::INFINITY, 0.0_f64);
        let mut z = Vec::with_capacity(self.n);
        for (i, r) in upper.chunks_exact(w).enumerate() {
            lo = lo.min(r[i].abs());
            hi = hi.max(r[i].abs());
            z.push(r[self.n]);
        }
        if lo <= finite(hi * self.n as f64, Stage::Solve)? * 2.22e-15 {
            return Err(Cause::RankDeficient);
        }
        let step = self.back(z.clone())?;
        let norm = finite((dot(&z, &z) / self.n as f64).sqrt(), Stage::Solve)?;
        Ok((step, norm))
    }

    // Reversed forward substitution, including the order within each dot.
    fn back(&self, mut b: Vec<f64>) -> Result<Vec<f64>, Cause> {
        for i in (0..self.n).rev() {
            let row = &self.data[i * (self.n + 1)..];
            let sum = (i + 1..self.n).rev().fold(0., |s, k| s + row[k] * b[k]);
            b[i] = finite((b[i] - sum) / row[i], Stage::Solve)?;
        }
        Ok(b)
    }

    pub(super) fn covariance(&self, scales: &[f64]) -> Result<Vec<f64>, Cause> {
        let n = self.n;
        let mut inv = vec![0.; n * n];
        for j in 0..n {
            let mut unit = vec![0.; n];
            unit[j] = 1.;
            for (i, x) in self.back(unit)?.into_iter().enumerate() {
                inv[i * n + j] = finite(x * scales[i], Stage::Covariance)?;
            }
        }
        sandwich_rows(&inv, &inv, n)
    }
}

// A B^T in physical column order.
pub(super) fn sandwich_rows(a: &[f64], b: &[f64], n: usize) -> Result<Vec<f64>, Cause> {
    let mut product = Vec::with_capacity(n * n);
    for row in a.chunks_exact(n) {
        for col in b.chunks_exact(n) {
            product.push(finite(dot(row, col), Stage::Covariance)?);
        }
    }
    Ok(product)
}

#[cfg(test)]
mod tests {
    use super::square;

    #[test]
    fn givens_uses_runtime_power() {
        for x in [0.5_f64, 0.7917888306716678, -0.7917888306716678] {
            assert_eq!(
                square(x),
                std::hint::black_box(x).powf(std::hint::black_box(2.0))
            );
            #[cfg(all(target_os = "macos", target_arch = "aarch64"))]
            if x.abs() != 0.5 {
                assert_ne!(square(x), x * x);
                assert_eq!(square(x), 0.626929552376407);
            }
        }
    }
}
