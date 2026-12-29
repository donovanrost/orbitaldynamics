//! Dormand–Prince 5(4) in the quaternion embedding. Wheel rates are constant
//! over each hold, so their integral is exact and has zero embedded error.
use crate::math::*;
use crate::{Error, Solver};

pub type State = [f64; 10]; // q, body rate, inertial angular impulse
pub fn project(y: &mut State) -> f64 {
    let (q, d) = unit(q4(y));
    y[..4].copy_from_slice(&q);
    d
}

/// Accepted and rejected attempts, derivative calls and maximum pre-projection
/// quaternion norm defect over accepted steps.
#[derive(Default, Debug)]
pub struct Stats {
    pub accepted: usize,
    pub rejected: usize,
    pub rhs: usize,
    pub max_norm_defect: f64,
}
pub struct Step {
    pub start: f64,
    pub end: f64,
    pub state: State,
    pub defect: f64,
    initial: State,
    k: [State; 7],
}
impl Step {
    pub fn sample(&self, t: f64) -> (State, f64) {
        if t == self.end {
            return (self.state, self.defect);
        }
        // Shampine's fourth-order extension in nested form (DOPRI5).
        let h = self.end - self.start;
        let x = (t - self.start) / h;
        let [a, _, c, d, e, f, g] = &self.k;
        let mut y = std::array::from_fn(|i| {
            let delta = self.state[i] - self.initial[i];
            let left = h * a[i] - delta;
            let right = delta - h * g[i] - left;
            let correction = h
                * (-12715105075. / 11282082432. * a[i] + 87487479700. / 32700410799. * c[i]
                    - 10690763975. / 1880347072. * d[i]
                    + 701980252875. / 199316789632. * e[i]
                    - 1453857185. / 822651844. * f[i]
                    + 69997945. / 29380423. * g[i]);
            self.initial[i] + x * (delta + (1. - x) * (left + x * (right + (1. - x) * correction)))
        });
        let defect = project(&mut y);
        (y, defect)
    }
}

fn combine<const N: usize>(y: State, h: f64, terms: [(f64, &State); N]) -> State {
    std::array::from_fn(|i| y[i] + h * terms.iter().map(|(a, k)| a * k[i]).sum::<f64>())
}

pub fn advance(
    s: &Solver,
    stats: &mut Stats,
    mut t: f64,
    stop: f64,
    mut y: State,
    mut rhs: impl FnMut(f64, State) -> Result<State, Error>,
    mut emit: impl FnMut(&Step) -> Result<(), Error>,
) -> Result<(State, f64), Error> {
    let mut h = s.max_step_s.min(stop - t);
    let mut a = rhs(t, y)?;
    stats.rhs += 1;
    let mut defect = 0.;
    while t < stop {
        if stats.accepted + stats.rejected >= s.max_steps {
            return Err(Error::StepLimit);
        }
        let end = if h >= stop - t { stop } else { t + h };
        h = end - t;
        if h <= 0. || (h < s.min_step_s && end < stop) {
            return Err(Error::StepUnderflow);
        }
        let b = rhs(t + h / 5., combine(y, h, [(1. / 5., &a)]))?;
        let c = rhs(t + h * 0.3, combine(y, h, [(3. / 40., &a), (9. / 40., &b)]))?;
        let d = rhs(
            t + h * 0.8,
            combine(y, h, [(44. / 45., &a), (-56. / 15., &b), (32. / 9., &c)]),
        )?;
        let e = rhs(
            t + h * 8. / 9.,
            combine(
                y,
                h,
                [
                    (19372. / 6561., &a),
                    (-25360. / 2187., &b),
                    (64448. / 6561., &c),
                    (-212. / 729., &d),
                ],
            ),
        )?;
        let f = rhs(
            end,
            combine(
                y,
                h,
                [
                    (9017. / 3168., &a),
                    (-355. / 33., &b),
                    (46732. / 5247., &c),
                    (49. / 176., &d),
                    (-5103. / 18656., &e),
                ],
            ),
        )?;
        let mut next = combine(
            y,
            h,
            [
                (35. / 384., &a),
                (500. / 1113., &c),
                (125. / 192., &d),
                (-2187. / 6784., &e),
                (11. / 84., &f),
            ],
        );
        let mut g = rhs(end, next)?;
        stats.rhs += 6;
        let diff = combine(
            [0.; 10],
            h,
            [
                (71. / 57600., &a),
                (-71. / 16695., &c),
                (71. / 1920., &d),
                (-17253. / 339200., &e),
                (22. / 525., &f),
                (-1. / 40., &g),
            ],
        );
        let mut err = 0.;
        for i in 0..10 {
            let abs = match i {
                0..=3 => s.atol_q,
                4..=6 => s.atol_rate,
                _ => s.atol_impulse,
            };
            let scale = abs + s.rtol * y[i].abs().max(next[i].abs());
            err += (diff[i] / scale).powi(2);
        }
        err = (err / 10.).sqrt();
        if !err.is_finite() {
            return Err(Error::NumericalRange);
        }
        if err <= 1. {
            stats.accepted += 1;
            let n = q4(&next).iter().map(|x| x * x).sum::<f64>().sqrt();
            defect = project(&mut next);
            stats.max_norm_defect = stats.max_norm_defect.max(defect);
            // Projection changes only qdot. All physical rotations already used unit q.
            for value in &mut g[..4] {
                *value /= n
            }
            emit(&Step {
                start: t,
                end,
                initial: y,
                state: next,
                defect,
                k: [a, b, c, d, e, f, g],
            })?;
            a = g;
            t = end;
            y = next;
        } else {
            stats.rejected += 1;
        }
        h = (h * (0.9 * err.powf(-0.2)).clamp(0.1, 5.)).min(s.max_step_s);
    }
    Ok((y, defect))
}
