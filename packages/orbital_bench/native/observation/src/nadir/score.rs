//! Independent flow, frame derivatives and continuous containment checks.
use super::*;
type Pv = [V; 2];

fn field(r: V) -> V {
    let d = norm(r);
    let f = 398600.4418 / d.powi(3);
    let j = 1.5 * 0.00108262668 * (6378.1363 / d).powi(2);
    let z = 5. * (r[2] / d).powi(2);
    from_fn(|i| -f * r[i] * (1. + j * ((if i == 2 { 3. } else { 1. }) - z)))
}

// Classical RK4 at 1/8 s, restarting from the supplied state. No
// navigation predictor or gravity gradient in this calculation.
fn flow(y: Pv, h: f64) -> Pv {
    let slope = |[r, v]: Pv| [v, field(r)];
    let advance = |k: Pv, dt: f64| from_fn(|i| add(y[i], scale(k[i], dt)));
    let a = slope(y);
    let b = slope(advance(a, h / 2.));
    let c = slope(advance(b, h / 2.));
    let d = slope(advance(c, h));
    advance(
        from_fn(|i| add(add(a[i], d[i]), scale(add(b[i], c[i]), 2.))),
        h / 6.,
    )
}
fn frame([r, v]: Pv) -> Truth {
    // Jerk affects angular acceleration only. This oracle uses the rate.
    Truth::new([r, v, field(r), [0.; 3]])
}
impl Score {
    pub(super) fn reset(&mut self, start: Pv, end: Reference) {
        let fine = frame((0..8).fold(start, |x, _| flow(x, 0.125)));
        let error = [
            norm(rotation(axes(end), fine.rtn)),
            difference(end.rate, fine.rate),
        ];
        for (peak, x) in self.reset.iter_mut().zip(error) {
            *peak = peak.max(x * MICRO);
            assert!(*peak < 1.);
        }
    }
}

#[derive(Clone, Copy)]
pub(super) struct Window {
    pub start: usize,
    pub terms: V,
}
#[derive(Clone, Copy)]
struct Point {
    p: Plant,
    reference: Pv,
    ideal: Pv,
    time: f64,
}
impl Point {
    fn advance(mut self, u: [f64; 4], dt: f64) -> Self {
        self.p.advance(&Array, u, dt, 1, f64::sqrt, |_, _, _| {});
        self.reference = flow(self.reference, dt);
        self.ideal = flow(self.ideal, dt);
        self.time += dt;
        self
    }
}
impl Window {
    pub(super) fn check(
        self,
        score: &mut Score,
        k: usize,
        p: Plant,
        u: [f64; 4],
        reference: Pv,
        ideal: &Truth,
    ) -> bool {
        let mut x = Point {
            p,
            reference,
            ideal: [
                ideal.state[..3].try_into().unwrap(),
                ideal.state[3..].try_into().unwrap(),
            ],
            time: (k - self.start) as f64,
        };
        if k == self.start + 10 {
            return self.interval(score, x, u, 0., 0);
        }
        let mut ok = true;
        for _ in 0..8 {
            ok &= self.interval(score, x, u, 0.125, 12);
            x = x.advance(u, 0.125);
        }
        ok
    }

    fn interval(self, score: &mut Score, x: Point, u: [f64; 4], dt: f64, depth: u8) -> bool {
        let [e, w, a] = self.terms;
        let p = x.p;
        let t = x.time;
        let actual = axes(Reference {
            attitude: p.q,
            rate: p.rate,
            acceleration: [0.; 3],
        });
        let rate = rotate(p.q, p.rate);
        let relative = |pv| {
            let target = frame(pv);
            [
                norm(rotation(actual, target.rtn)) * MICRO,
                difference(rate, target.rate) * MICRO,
            ]
        };
        let [theta, v] = relative(x.reference);
        let [ape, speed] = relative(x.ideal);
        // Achieved torque and the independently checked total momentum,
        // plus reference acceleration. No control law or proposed growth here.
        let acc = norm([u[0], u[1], u[2] + u[3]]) * MICRO / 5. + 11.;
        let upper = theta + dt * (v + dt * acc / 2.);
        let physical = ape + dt * (speed + dt * acc / 2.);
        if upper > e + t * (w + t * a / 2.) || v + dt * acc > w + t * a || physical >= 50000. {
            if depth == 0 {
                return false;
            }
            return self.interval(score, x, u, dt / 2., depth - 1)
                && self.interval(score, x.advance(u, dt / 2.), u, dt / 2., depth - 1);
        }
        score.checks += 1;
        score.tracking = score.tracking.max(upper);
        score.ape = score.ape.max(physical);
        score.rate = score.rate.max(v + dt * acc);
        true
    }
}
