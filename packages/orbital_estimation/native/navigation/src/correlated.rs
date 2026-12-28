//! Experimental diagonal white plus stationary, common-pole receiver errors.
//! All standard deviations are per axis in km and km/s.
use super::*;
use kernel::{gated, index, lower};

#[derive(Clone, Copy)]
pub struct Receiver {
    pub white: [f64; 2],
    pub stationary: [f64; 2],
    pub rho: f64,
}

#[derive(Default)]
pub struct Workspace {
    rk: Scratch,
    array: [[f64; 18]; 18],
}

/// Orbit first so its marginal Cholesky factor is already in estimate order.
#[derive(Clone, Copy)]
pub struct Augmented<S, P = ()> {
    orbit: Navigator<S, P>,
    bias: State,
    // Remaining six rows of the joint lower triangle.
    rows: [f64; 57],
    white: [f64; 2],
    drive: [f64; 2],
    rho: f64,
}

impl<S: Sqrt> Augmented<S> {
    /// The prior is the first measured PV, never assimilated twice.
    /// Disable editing only for unconditioned consistency experiments.
    pub fn new(tag: i64, value: State, model: Receiver, edit: bool) -> Result<Self, Status> {
        Self::configured(tag, value, model, edit, ())
    }
}
impl<S: Sqrt, P: Perturbation> Augmented<S, P> {
    pub fn configured(
        tag: i64,
        value: State,
        model: Receiver,
        edit: bool,
        perturbation: P,
    ) -> Result<Self, Status> {
        let Receiver {
            white,
            stationary,
            rho,
        } = model;
        if !(0.0..1.0).contains(&rho)
            || !white
                .iter()
                .chain(&stationary)
                .all(|x| x.is_finite() && *x > 0.)
        {
            return Err(InvalidInput);
        }
        let mut orbit = Navigator::<S, P>::configured(perturbation, edit);
        let mut factor = [0.; 21];
        let mut rows = [0.; 57];
        let drive = stationary.map(|x| x * S::sqrt((1. - rho) * (1. + rho)));
        for i in 0..6 {
            let w = white[i / 3];
            let b = stationary[i / 3];
            let d = S::sqrt(w * w + b * b);
            factor[index(i, i)] = d;
            // True minus estimated errors are (-b-w, b).
            rows[index(i + 6, i) - 21] = -b * (b / d);
            rows[index(i + 6, i + 6) - 21] = w * (b / d);
            if !(rows[index(i + 6, i + 6) - 21] > 0. && drive[i / 3] > 0.) {
                return Err(InvalidInput);
            }
        }
        orbit.initialize(&Prior {
            tag,
            last_accepted: tag,
            state: value,
            factor,
        })?;
        Ok(Self {
            orbit,
            bias: [0.; 6],
            rows,
            white,
            drive,
            rho,
        })
    }

    pub fn navigator(&self) -> &Navigator<S, P> {
        &self.orbit
    }

    /// The optional measurement belongs to this tick. The receiver model is fixed.
    pub fn step(&mut self, tag: i64, fix: Option<&State>, s: &mut Workspace) -> Report {
        let Some(e) = self.orbit.estimate.as_mut() else {
            return NotInitialized.into();
        };
        if !e.valid {
            return RestartRequired.into();
        }
        match tag.checked_sub(e.orbit.tag) {
            None => return InvalidInput.into(),
            Some(0) => return Duplicate.into(),
            Some(..0) => return Late.into(),
            Some(MINUTE) => (),
            _ => return OffGrid.into(),
        }
        if self.orbit.perturbation.elapsed(tag).is_none() {
            return FieldHorizon.into();
        }
        let Some(age) = tag.checked_sub(e.orbit.last_accepted) else {
            return InvalidInput.into();
        };
        let p = &mut e.orbit;
        let profile = &self.orbit.profile;
        profile.integrate::<S>(&p.state, &mut s.rk, &self.orbit.perturbation);
        let (blocks, _) = s.array.as_flattened_mut().as_chunks_mut::<24>();
        let Some(a) = blocks.first_chunk_mut::<12>() else {
            return NumericalError.into();
        };
        let [rr, vr, vv] = profile.noise;
        let mut packed = self.rows.iter();
        for i in 0..6 {
            a[i] = [0.; 24];
            for j in 0..6 {
                for k in j..6 {
                    a[i][j] += s.rk.flow[i][k + 1] * p.factor[index(k, j)];
                }
            }
            a[i][12 + i] = if i < 3 { rr } else { vv };
            if i >= 3 {
                a[i][9 + i] = vr;
            }
            a[6 + i] = [0.; 24];
            for (entry, value) in a[6 + i].iter_mut().take(7 + i).zip(&mut packed) {
                *entry = self.rho * value;
            }
            a[6 + i][18 + i] = self.drive[i / 3];
        }
        let x = core::array::from_fn(|i| s.rk.flow[i][0]);
        let b = self.bias.map(|v| v * self.rho);
        let report =
            if !lower::<S, 12, 12, 24>(a) || !commit::<12, 24, 0>(a, p, &mut self.rows, x, b) {
                NumericalError.into()
            } else {
                self.bias = b;
                p.tag = tag;
                if age > VALIDITY {
                    Expired.into()
                } else if let Some(z) = fix {
                    if z.iter().all(|x| x.is_finite()) {
                        correct::<S>(
                            p,
                            &mut self.rows,
                            &mut self.bias,
                            self.white,
                            z,
                            profile.edit,
                            &mut s.array,
                        )
                    } else {
                        InvalidInput.into()
                    }
                } else {
                    Missing.into()
                }
            };
        e.valid = !matches!(report.status, Expired | NumericalError);
        if p.tag == tag {
            let count = if report.status == Accepted {
                p.last_accepted = tag;
                &mut e.accepted
            } else if fix.is_some() {
                &mut e.rejected
            } else {
                &mut e.missing
            };
            *count = count.saturating_add(1);
        }
        if e.valid && !self.orbit.perturbation.refresh::<S>(p) {
            e.valid = false;
            e.outcome = NumericalError.into();
            return e.outcome;
        }
        e.outcome = report;
        report
    }
}

fn commit<const R: usize, const C: usize, const OFFSET: usize>(
    a: &[[f64; C]; R],
    p: &mut Prior,
    rows: &mut [f64; 57],
    x: State,
    b: State,
) -> bool {
    if !x.iter().chain(&b).all(|v| v.is_finite()) {
        return false;
    }
    for i in 0..12 {
        for j in 0..=i {
            if !a[i + OFFSET][j + OFFSET].is_finite() {
                return false;
            }
        }
    }
    p.state = x;
    for i in 0..6 {
        for j in 0..=i {
            p.factor[index(i, j)] = a[i + OFFSET][j + OFFSET];
        }
        for j in 0..=i + 6 {
            rows[index(i + 6, j) - 21] = a[i + 6 + OFFSET][j + OFFSET];
        }
    }
    true
}

fn correct<S: Sqrt>(
    p: &mut Prior,
    rows: &mut [f64; 57],
    bias: &mut State,
    white: [f64; 2],
    z: &State,
    edit: bool,
    a: &mut [[f64; 18]; 18],
) -> Report {
    // Reduce [sqrt(W), H L; 0, L] with H = [I I].
    *a = [[0.; 18]; 18];
    for i in 0..6 {
        a[i][i] = white[i / 3];
        for j in 0..=i {
            a[i + 6][6 + j] = p.factor[index(i, j)];
        }
        for j in 0..=i + 6 {
            a[i + 12][6 + j] = rows[index(i + 6, j) - 21];
            a[i][6 + j] = a[i + 6][6 + j] + a[i + 12][6 + j];
        }
    }
    if !lower::<S, 18, 18, 18>(a) {
        return NumericalError.into();
    }
    let mut w = [0.; 6];
    let mut nis = 0.;
    for i in 0..6 {
        let mut residual = z[i] - p.state[i] - bias[i];
        for (j, v) in w.iter().take(i).enumerate() {
            residual -= a[i][j] * v;
        }
        w[i] = residual / a[i][i];
        nis += w[i] * w[i];
    }
    if !nis.is_finite() {
        if !edit {
            return NumericalError.into();
        }
        nis = f64::INFINITY;
    }
    if edit && gated(nis) {
        return Report {
            status: InnovationGate,
            nis: Some(nis),
        };
    }
    let delta = |i: usize| a[i][..6].iter().zip(w).map(|(x, y)| x * y).sum::<f64>();
    let x = core::array::from_fn(|i| p.state[i] + delta(i + 6));
    let b = core::array::from_fn(|i| bias[i] + delta(i + 12));
    if !commit::<18, 18, 6>(a, p, rows, x, b) {
        return NumericalError.into();
    }
    *bias = b;
    Report {
        status: Accepted,
        nis: Some(nis),
    }
}

#[cfg(test)]
mod tests;
