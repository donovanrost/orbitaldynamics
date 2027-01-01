use crate::{finite, Error, Kinematic, State};
use std::array::from_fn;

/// Source origin position and coordinate velocity, expressed in target axes.
#[derive(Clone, Copy, Debug)]
pub struct Transform {
    pub rotation: Kinematic,
    pub offset: Option<State>,
}

#[derive(Clone, Debug)]
pub struct Fix<const N: usize> {
    pub observed: [f64; N],
    pub covariance: [[f64; N]; N],
    /// Maps residuals back into the source axes.
    pub inverse: [[f64; N]; N],
    /// Lower Cholesky factor in source axes, zero above the diagonal.
    pub raw_lower: [[f64; N]; N],
}

fn dot(a: &[f64], b: &[f64]) -> f64 {
    a.iter().zip(b).fold(0.0, |s, (x, y)| s + x * y)
}

fn lower<const N: usize>(c: &[[f64; N]; N]) -> Result<[[f64; N]; N], Error> {
    let mut l = [[0.; N]; N];
    let scales: [f64; N] = from_fn(|i| c[i][i].sqrt());
    for i in 0..N {
        if c[i][i] <= 0.
            || (0..N).any(|j| (c[i][j] - c[j][i]).abs() > 1e-13 * scales[i] * scales[j])
        {
            return Err(Error::InvalidCovariance);
        }
    }
    for i in 0..N {
        for j in 0..i {
            l[i][j] = finite((c[i][j] - dot(&l[j][..j], &l[i][..j])) / l[j][j])?;
        }
        let pivot = finite(c[i][i] - dot(&l[i][..i], &l[i][..i]))?;
        if pivot <= 0. {
            return Err(Error::InvalidCovariance);
        }
        l[i][i] = pivot.sqrt();
    }
    Ok(l)
}

fn rotate(t: Kinematic, x: State) -> State {
    let [x, y, z, u, v, w] = x;
    let ([a, b, c], [d, e, f]) = t.apply([x, y, z], [u, v, w]);
    [a, b, c, d, e, f]
}

fn matrix<const N: usize>(t: Kinematic) -> [[f64; N]; N] {
    let mut m = [[0.; N]; N];
    for j in 0..N {
        let mut basis = [0.; 6];
        basis[j] = 1.;
        for (row, x) in m.iter_mut().zip(rotate(t, basis)) {
            row[j] = x;
        }
    }
    m
}

impl Transform {
    /// Transform position (N=3) or position and velocity (N=6).
    /// Translation acts once on the value, never on uncertainty or residuals.
    pub fn prepare<const N: usize>(
        &self,
        value: [f64; N],
        covariance: [[f64; N]; N],
    ) -> Result<Fix<N>, Error> {
        if !matches!(N, 3 | 6)
            || value
                .iter()
                .chain(covariance.iter().flatten())
                .any(|x| !x.is_finite() || x.abs() > 1e15)
            || self
                .rotation
                .matrix
                .iter()
                .flatten()
                .chain(&self.rotation.omega)
                .chain(self.offset.iter().flatten())
                .any(|x| !x.is_finite())
        {
            return Err(Error::Malformed);
        }
        let raw_lower = lower(&covariance)?;
        let t = matrix::<N>(self.rotation);
        let inverse = matrix::<N>(self.rotation.inverse());
        let observed = if let Some(offset) = self.offset {
            let mut x = [0.; 6];
            x[..N].copy_from_slice(&value);
            let y = rotate(self.rotation, x);
            from_fn(|i| y[i] + offset[i])
        } else {
            t.map(|row| dot(&row, &value))
        };
        // Preserve the two ordered products (T C) Tᵀ, including both triangles.
        let columns: [[f64; N]; N] = from_fn(|j| from_fn(|i| covariance[i][j]));
        let tc = t.map(|row| columns.map(|col| dot(&row, &col)));
        let covariance = tc.map(|row| t.map(|col| dot(&row, &col)));
        for &x in observed
            .iter()
            .chain(covariance.iter().flatten())
            .chain(inverse.iter().flatten())
        {
            finite(x)?;
        }
        Ok(Fix {
            observed,
            covariance,
            inverse,
            raw_lower,
        })
    }
}
