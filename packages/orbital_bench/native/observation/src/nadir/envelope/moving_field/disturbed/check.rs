//! Independent checks on achieved segments. No controller gains or predicted torques.
use super::*;
use orbital_foundation_rotation::Vector3;

pub(super) fn momentum(p: Plant) -> V {
    let [x, y, z, u] = p.h;
    rotate(p.q.0, add([x, y, z + u], from_fn(|i| J[i] * p.rate.0[i])))
}

#[derive(Clone, Copy)]
pub(super) struct Hold<'a> {
    pub sky: &'a [Sky],
    pub load: Load,
    pub u: [f64; 4],
    pub dt: f64,
}

impl Hold<'_> {
    pub fn advance(self, p: &mut Plant, t: f64, expected: &mut V, stats: &mut Stats) {
        let mut impulse = [0.; 4];
        let before = p.h;
        let mut duration = 0.;
        let load = |s, q| self.load.torque(self.sky, s, q);
        let a = rotate(p.q.0, load(t, p.q.0));
        p.loaded(
            &Vehicle,
            self.u,
            self.dt,
            1,
            f64::sqrt,
            |actual, _, dt| {
                duration += dt;
                for (i, u) in actual.into_iter().enumerate() {
                    assert!(u.abs() <= 0.02 && (u == self.u[i] || u == 0.));
                    stats.torque = stats.torque.max(u.abs());
                    impulse[i] += dt * u;
                }
            },
            |s, q, _| Vector3(load(t + s, q.0)),
        );
        assert!((duration - self.dt).abs() < 1e-15);
        for i in 0..4 {
            let free = before[i] + self.u[i] * self.dt;
            assert!((free.clamp(-0.2, 0.2) - p.h[i]).abs() < 1e-14);
            assert!((p.h[i] - before[i] - impulse[i]).abs() < 1e-14);
            stats.stops += usize::from(free.abs() > 0.2);
            stats.wheel = stats.wheel.max(p.h[i].abs());
        }
        // Endpoint trapezoid, independent of the four internal stages.
        let b = rotate(p.q.0, load(t + self.dt, p.q.0));
        *expected = add(*expected, scale(add(a, b), self.dt / 2.));
        stats.load = stats.load.max(norm(a)).max(norm(b));
        stats.balance = stats.balance.max(difference(momentum(*p), *expected));
        assert!(stats.balance < 1e-7, "balance {}", stats.balance);
        assert!((p.q.0.iter().map(|x| x * x).sum::<f64>() - 1.).abs() < 1e-12);
    }
    // H can change only by external impulse. Solve the scalar inequality
    // for maximum speed over this interval before bounding angular acceleration.
    pub fn acceleration(self, p: Plant) -> f64 {
        let h = norm(momentum(p)) + self.dt * self.load.limit();
        let [x, y, z, u] = self.u;
        let torque = norm([x, y, z.abs() + u.abs()]) + self.load.limit();
        (torque + h * norm(p.rate.0)) / (4. - self.dt * h)
    }
}

#[derive(Clone, Copy)]
pub(super) struct Interval<'a> {
    pub hold: Hold<'a>,
    pub p: Plant,
    pub flow: Flow<'a>,
    pub pv: [V; 2],
    pub t: f64,
    pub terms: V,
}
impl Interval<'_> {
    pub fn check(self, stats: &mut Stats, depth: u8, witnessed: &mut bool) -> bool {
        let Self {
            hold,
            p,
            flow,
            pv,
            t,
            terms: [e, w, a],
        } = self;
        let reference = flow.frame(pv);
        let pose = axes(Reference {
            attitude: p.q,
            rate: p.rate,
            acceleration: Vector3::ZERO,
        });
        let theta = norm(rotation(pose, reference.rtn)) * MICRO;
        let v = difference(rotate(p.q.0, p.rate.0), reference.rate) * MICRO;
        let acc = hold.acceleration(p) * MICRO + 10.;
        let dt = hold.dt;
        let speed = w + t * a;
        let initial = theta <= e + t * (w + 0.5 * t * a) && v <= speed;
        stats.peak = stats.peak.max(theta);
        // A linear speed majorant below W+At at both ends is below it
        // throughout. Integration from the left angle proves containment.
        if initial && v + dt * acc <= speed + dt * a {
            return true;
        }
        if !initial {
            *witnessed = true;
            return false;
        }
        if depth == 0 {
            stats.unresolved += 1;
            return false;
        }
        let half = dt / 2.;
        let left = Self {
            hold: Hold { dt: half, ..hold },
            ..self
        };
        if !left.check(stats, depth - 1, witnessed) {
            return false;
        }
        let mut right = left;
        right.p.loaded(
            &Vehicle,
            hold.u,
            half,
            1,
            f64::sqrt,
            |_, _, _| {},
            |s, q, _| Vector3(hold.load.torque(hold.sky, t.fract() + s, q.0)),
        );
        right.pv = flow.step(pv, half);
        right.flow.elapsed += half;
        right.t += half;
        right.check(stats, depth - 1, witnessed)
    }
}

pub(super) fn absolute(p: Plant, ideal: &Truth) -> (f64, f64) {
    let pose = axes(Reference {
        attitude: p.q,
        rate: p.rate,
        acceleration: Vector3::ZERO,
    });
    (
        norm(rotation(pose, ideal.rtn)) * MICRO,
        difference(rotate(p.q.0, p.rate.0), ideal.rate) * MICRO,
    )
}

pub(super) fn prior_bias(first: State, q: [f64; 4], bias: f64, radial: bool) -> [f64; 4] {
    let r = first[..3].try_into().unwrap();
    let axis = if radial {
        r
    } else {
        geometry::cross(r, first[3..].try_into().unwrap())
    };
    let [w, x, y, z] = q;
    let [x, y, z] = rotate([w, -x, -y, -z], scale(axis, bias / norm(axis)));
    [x, y, z / 2., z / 2.]
}

// Independent ground calculation for the two registered, cleared windows.
// Use principal angle and inertial relative speed instead of the step's
// quaternion ratio and body subtraction. Bound rounding differences explicitly.
pub(super) fn admission(t: &Tick, r: Reference, load: Load, evidence: Option<[u64; 3]>) {
    let q = t.estimate.attitude;
    let w = t.estimate.body_rate;
    let [x, y, z, u] = t.feedback.unwrap().value;
    let h = rotate(q.0, [x + 4. * w.0[0], y + 5. * w.0[1], z + u + 6. * w.0[2]]);
    let pose = angle(q.0, r.attitude.0);
    let speed = difference(rotate(q.0, w.0), r.rate.0);
    let measured = |x: f64| (x * 57_295_780.).floor() + 2.;
    let e = measured(2. * (pose / 2.).tan());
    let initial = measured(speed) + 12.;
    let mut known = norm(w.0) <= 0.002 && norm(h) <= 0.25 && e <= 45000. && initial < 114590.;
    let mut v = initial;
    let mut position = e + 50.;
    let l = 0.0005 + 10. * load.limit();
    let total = norm(h) + l;
    let base = MICRO * norm(geometry::cross(r.rate.0, h)) + 110. * norm(h) + 0.0014 * MICRO * l;
    let mut a = 0.;
    for _ in 0..10 {
        // Solve the implicit hold inequality by iteration.
        let mut next = v;
        for _ in 0..24 {
            let gyro = (base + total * (next + 11.)) / 2.;
            a = (position + 50.) / 100.
                + 1.76
                + 0.002 * (v + 11.)
                + 24.
                + MICRO * load.limit() / 4.
                + gyro
                + 0.0014 * next;
            next = v + a;
        }
        a = (a + 1e-8).ceil();
        position += v + (a / 2.).ceil();
        v += a;
        known &= v + 80226. < 114590.;
    }
    assert_eq!(
        evidence,
        known.then_some([e as u64, initial as u64, a as u64])
    );
}
