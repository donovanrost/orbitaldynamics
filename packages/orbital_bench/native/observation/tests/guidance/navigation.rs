//! Host-only consumer and evaluator. No truth enters the guidance path.
use super::{
    evaluator::{Invalid, Orbit, nadir},
    oracle::{angle, difference, norm, rotate},
};
use control::{Reference, Vector as V};
use nav::{Navigator, Scratch, State, Status, Unusable};
use tag::{Gps, ScenarioEpoch};

#[derive(Clone, Copy)]
struct Host;
impl nav::Sqrt for Host {
    fn sqrt(x: f64) -> f64 {
        x.sqrt()
    }
}
type Nav = Navigator<Host>;
const ORIGIN: i64 = 820_929_600_000_000_000;
const SECOND: i64 = 1_000_000_000;
const SIGMA: State = [0.005, 0.005, 0.005, 0.00005, 0.00005, 0.00005];
const MICRO: f64 = 180e6 / std::f64::consts::PI;
const LIMIT: V = [5000., 1., 0.1];

fn initialize(state: State) -> Nav {
    let mut n = Nav::gnss_minute();
    let mut factor = [0.; 21];
    for (i, s) in SIGMA.into_iter().enumerate() {
        factor[i * (i + 3) / 2] = s;
    }
    n.initialize(&nav::Prior {
        tag: ORIGIN,
        last_accepted: ORIGIN,
        state,
        factor,
    })
    .unwrap();
    n
}

fn orbit(n: &Nav, now: i64) -> Result<Orbit, Unusable> {
    let k = n.kinematics(now)?;
    Ok(Orbit {
        tag: ScenarioEpoch(Gps(ORIGIN)).map(k.tag).unwrap(),
        r: k.r,
        v: k.v,
        a: Some(k.a),
        j: Some(k.j),
    })
}

fn guidance(now: i64, o: Option<&Orbit>) -> Result<Reference, Invalid> {
    let time = ScenarioEpoch(Gps(ORIGIN)).to_scenario(Gps(now)).unwrap();
    nadir::<Host>(time, o, [1., 0., 0., 0.])
}

#[test]
fn synchronous_consumer() {
    let mut n = initialize([6778., 0., 0., 0., 4.6, 6.1]);
    for minute in 0..5 {
        let t = ORIGIN + minute * nav::MINUTE;
        for now in [t, t + 1, t + nav::MINUTE] {
            let o = orbit(&n, now).unwrap();
            assert_eq!(o.tag.valid_through.0, 300_000_000_000);
            guidance(now, Some(&o)).unwrap();
        }
        n.step(t + nav::MINUTE, None, &mut Scratch::default());
    }
    let end = ORIGIN + 5 * nav::MINUTE;
    guidance(end, Some(&orbit(&n, end).unwrap())).unwrap();
    for (now, cause) in [(end - 1, Unusable::Early), (end + 1, Unusable::Expired)] {
        let result = orbit(&n, now);
        assert_eq!(result.err(), Some(cause));
        assert_eq!(
            guidance(now, result.as_ref().ok()).err(),
            Some(Invalid::Quality)
        );
    }
}

fn add(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] + b[i])
}
fn sub(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] - b[i])
}
fn scale(a: V, k: f64) -> V {
    a.map(|x| x * k)
}
fn dot(a: V, b: V) -> f64 {
    a.into_iter().zip(b).map(|(x, y)| x * y).sum()
}
fn cross([x, y, z]: V, [a, b, c]: V) -> V {
    [y * c - z * b, z * a - x * c, x * b - y * a]
}

// Value and first two time derivatives. Differentiate x = |x| e twice.
type Jet = [V; 3];
fn unit([x, v, a]: Jet) -> Jet {
    let d = norm(x);
    let e = scale(x, 1. / d);
    let speed = dot(e, v);
    let de = scale(sub(v, scale(e, speed)), 1. / d);
    let dd = dot(de, v) + dot(e, a);
    [
        e,
        de,
        scale(sub(sub(a, scale(e, dd)), scale(de, 2. * speed)), 1. / d),
    ]
}
fn product([x, v, a]: Jet, [y, w, b]: Jet) -> Jet {
    [
        cross(x, y),
        add(cross(v, y), cross(x, w)),
        add(add(cross(a, y), scale(cross(v, w), 2.)), cross(x, b)),
    ]
}

struct Truth {
    state: State,
    rtn: [V; 3],
    rate: V,
    accel: V,
}
impl Truth {
    fn new([r, v, a, j]: [V; 4]) -> Self {
        let radial = unit([r, v, a]);
        let normal = unit(product([r, v, a], [v, a, j]));
        let axes = [radial, product(normal, radial), normal];
        let angular = |k: usize| {
            scale(
                axes.iter().map(|e| cross(e[0], e[k])).fold([0.; 3], add),
                0.5,
            )
        };
        Self {
            state: [r[0], r[1], r[2], v[0], v[1], v[2]],
            rtn: axes.map(|e| e[0]),
            rate: angular(1),
            accel: angular(2),
        }
    }
}

fn rotation(actual: [V; 3], expected: [V; 3]) -> V {
    let mut skew = [0.; 3];
    let mut trace = 0.;
    for (x, y) in actual.into_iter().zip(expected) {
        skew = add(skew, cross(y, x));
        trace += dot(x, y);
    }
    let s = norm(skew);
    assert!(trace > 1.); // Small-error study only.
    if s == 0. {
        skew
    } else {
        scale(skew, s.atan2(trace - 1.) / s)
    }
}

fn axes(reference: Reference) -> [V; 3] {
    // Undo the payload convention [T,-N,-R].
    [[0., 0., -1.], [1., 0., 0.], [0., -1., 0.]].map(|e| rotate(reference.attitude, e))
}
fn split(x: State) -> (V, V) {
    (x[..3].try_into().unwrap(), x[3..].try_into().unwrap())
}
fn q(r: V, v: V) -> f64 {
    norm(cross(r, v)) / dot(r, r)
}
fn maxima<const N: usize>(peak: &mut [f64; N], values: [f64; N]) {
    for (p, x) in peak.iter_mut().zip(values) {
        assert!(x.is_finite());
        *p = p.max(x.abs());
    }
}

#[derive(Default)]
struct Scores {
    pooled: [Vec<f64>; 3],
    failures: [usize; 3],
    failed: usize,
    first: Option<(usize, usize, V)>,
    ages: [[usize; 2]; 6],
    components: V,
    partials: [f64; 7],
    jumps: V,
    corrections: usize,
    unavailable: usize,
    shifts: [usize; 6],
    expired_ticks: usize,
    fixed_exceedances: usize,
}

impl Scores {
    fn score(&mut self, seed: usize, t: usize, n: &Nav, truth: &Truth, peak: &mut V) -> Reference {
        let now = ORIGIN + t as i64 * SECOND;
        let o = orbit(n, now).unwrap();
        let row = guidance(now, Some(&o)).unwrap();
        let delta = rotation(axes(row), truth.rtn);
        let error = scale(
            [
                norm(delta),
                difference(row.rate, truth.rate),
                difference(row.acceleration, truth.accel),
            ],
            MICRO,
        );
        maxima(peak, error);
        let age = (now - n.estimate().unwrap().orbit.last_accepted) / SECOND;
        let bin = ((age + 59) / 60) as usize;
        self.ages[bin][0] += 1;
        if exceeded(error) {
            if (1200..=1500).contains(&t) {
                self.fixed_exceedances += 1;
            }
            self.first.get_or_insert((seed, t, error));
            self.ages[bin][1] += 1;
        }
        for (pool, x) in self.pooled.iter_mut().zip(error) {
            pool.push(x);
        }
        let components = truth.rtn.map(|e| dot(delta, e));
        maxima(&mut self.components, scale(components, MICRO));

        let (r, v) = split(truth.state);
        let [radial, transverse, normal] = truth.rtn;
        let dr = sub(o.r, r);
        let dv = sub(o.v, v);
        let d = norm(r);
        let u = dot(v, radial);
        let b = dot(v, transverse);
        let dq = q(o.r, o.v) - q(r, v);
        let position = dot(normal, cross(dr, v)) / (d * d) - 2. * q(r, v) * dot(radial, dr) / d;
        let velocity = dot(transverse, dv) / d;
        let tilt = dot(normal, dv) / b;
        let roll = tilt - u * dot(normal, dr) / (d * b);
        maxima(
            &mut self.partials,
            [
                dq,
                position,
                velocity,
                dq - position - velocity,
                tilt,
                roll,
                components[0] - roll,
            ]
            .map(|x| x * MICRO),
        );
        row
    }

    fn finish(&mut self, peak: V) {
        self.failed += usize::from(exceeded(peak));
        for i in 0..3 {
            self.failures[i] += usize::from(peak[i] > LIMIT[i]);
        }
    }

    fn report(&mut self, case: &str) {
        println!(
            "{case} failures {} {:?} first {:?} ages {:?}",
            self.failed, self.failures, self.first, self.ages
        );
        for pool in &mut self.pooled {
            pool.sort_unstable_by(f64::total_cmp);
            println!(
                "{} p99.73/max {:.8e} {:.8e}",
                pool.len(),
                pool[(pool.len() * 9973).div_ceil(10000) - 1],
                pool.last().unwrap()
            );
        }
        println!(
            "RTN {:?} partials {:?} jumps {} {:?}",
            self.components, self.partials, self.corrections, self.jumps
        );
    }
}
fn exceeded(e: V) -> bool {
    (0..3).any(|i| e[i] > LIMIT[i])
}

fn trial(
    seed: usize,
    rho: f64,
    draws: &[State],
    truth: &[Truth],
    nominal: &mut Scores,
    outage: &mut Scores,
) {
    let mut noise = draws[0];
    let observed =
        |t: usize, e: State| std::array::from_fn(|i| truth[t].state[i] + SIGMA[i] * e[i]);
    let mut n = initialize(observed(0, noise));
    let mut latest = n;
    let mut gates = Vec::new();
    let mut scratch = Scratch::default();
    let mut peak = [0.; 3];
    let gain = (1. - rho * rho).sqrt();
    let mut covariance = [[0.; 6]; 6];
    for i in 0..6 {
        covariance[i][i] = SIGMA[i].powi(2);
    }
    for (minute, draw) in draws.iter().enumerate().skip(1) {
        let t = minute * 60;
        let tag = ORIGIN + t as i64 * SECOND;
        let left = (minute >= 20).then(|| nominal.score(seed, t, &n, &truth[t], &mut peak));
        noise = std::array::from_fn(|i| rho * noise[i] + gain * draw[i]);
        let fix = nav::Fix {
            tag,
            value: observed(t, noise),
            covariance,
        };
        let report = n.step(tag, Some(&fix), &mut scratch);
        let status = report.status;
        match status {
            Status::Accepted => {
                latest = n;
                gates.clear();
            }
            Status::InnovationGate => gates.push(report.nis.unwrap()),
            Status::Expired => {
                // Retain the failure in both trial denominators. An expiry
                // inside a scored window would require partial-row accounting.
                assert!(minute < 20);
                println!(
                    "expired seed {seed} rho {rho} minute {minute} last {} NIS {gates:?}",
                    (latest.tag().sample.0 - ORIGIN) / nav::MINUTE
                );
                for scores in [nominal, outage] {
                    scores.failed += 1;
                    scores.unavailable += 1;
                }
                return;
            }
            other => panic!("unexpected {other:?} at {seed} {minute} {rho}"),
        }
        let Some(before) = left else { continue };
        let after = nominal.score(seed, t, &n, &truth[t], &mut peak);
        if status == Status::Accepted {
            nominal.corrections += 1;
            maxima(
                &mut nominal.jumps,
                scale(
                    [
                        angle(before.attitude, after.attitude),
                        difference(before.rate, after.rate),
                        difference(before.acceleration, after.acceleration),
                    ],
                    MICRO,
                ),
            );
        }
        if minute == 20 {
            // A gated fix cannot reset the age. Retain every paired seed
            // and score the complete coast from its actual last acceptance.
            let mut coast = latest;
            let tag = coast.tag().sample.0;
            let t = ((tag - ORIGIN) / SECOND) as usize;
            outage.shifts[(1200 - t) / 60] += 1;
            if t != 1200 {
                println!("shifted outage seed {seed} rho {rho} start {t}");
            }
            let mut worst = [0.; 3];
            for age in 0..=300 {
                if age > 0 && age % 60 == 0 {
                    assert_eq!(
                        coast
                            .step(tag + age as i64 * SECOND, None, &mut scratch)
                            .status,
                        Status::Missing
                    );
                }
                outage.score(seed, t + age, &coast, &truth[t + age], &mut worst);
            }
            assert_eq!(
                coast.kinematics(tag + 300 * SECOND + 1).unwrap_err(),
                Unusable::Expired
            );
            // Also check the fixed 20–25 minute window. The final commit
            // remains healthy until the next step but its tag has expired.
            for time in t + 301..=1500 {
                assert_eq!(
                    coast.kinematics(ORIGIN + time as i64 * SECOND).unwrap_err(),
                    Unusable::Expired
                );
                outage.expired_ticks += 1;
            }
            outage.finish(worst);
        }
        if minute < 30 {
            for dt in 1..60 {
                nominal.score(seed, t + dt, &n, &truth[t + dt], &mut peak);
            }
        }
    }
    nominal.finish(peak);
}

fn check_models(truth: &[Truth], full: &[State]) {
    let mut common = [0.; 3];
    for x in truth {
        let o = orbit(&initialize(x.state), ORIGIN).unwrap();
        let row = guidance(ORIGIN, Some(&o)).unwrap();
        maxima(
            &mut common,
            [
                norm(rotation(axes(row), x.rtn)),
                difference(row.rate, x.rate),
                difference(row.acceleration, x.accel),
            ],
        );
    }
    println!("common SI {common:?}");
    assert!(common[0] < 1e-13 && common[1] < 1e-15 && common[2] < 1e-17);
    let mut mismatch = [0.; 2];
    for pair in full.windows(2) {
        let k = initialize(pair[0])
            .kinematics(ORIGIN + nav::MINUTE)
            .unwrap();
        let (r, v) = split(pair[1]);
        let frame = |p, w| Truth::new([p, w, [0.; 3], [0.; 3]]).rtn;
        maxima(
            &mut mismatch,
            [
                norm(rotation(frame(k.r, k.v), frame(r, v))),
                q(k.r, k.v) - q(r, v),
            ]
            .map(|x| x * MICRO),
        );
    }
    println!("full force frame and q {mismatch:?}");
}

#[test]
#[ignore = "run with dev/navigation_queries.py"]
fn receiver_study() {
    let data = std::fs::read(std::env::var("QUERY_INPUTS").unwrap()).unwrap();
    let (words, tail) = data.as_chunks::<8>();
    assert!(tail.is_empty());
    let mut values = words.iter().copied().map(f64::from_le_bytes);
    let truth: Vec<_> = (0..=1800)
        .map(|_| {
            Truth::new(std::array::from_fn(|_| {
                std::array::from_fn(|_| values.next().unwrap())
            }))
        })
        .collect();
    let mut state = || std::array::from_fn(|_| values.next().unwrap());
    let full: Vec<State> = (0..61).map(|_| state()).collect();
    check_models(&truth, &full);
    let draws: Vec<State> = (0..31000).map(|_| state()).collect();
    assert_eq!(values.next(), None);
    for rho in [0., (-1f64).exp(), (-0.2f64).exp()] {
        let mut nominal = Scores::default();
        let mut outage = Scores::default();
        for (index, tape) in draws.as_chunks::<31>().0.iter().enumerate() {
            trial(index + 1, rho, tape, &truth, &mut nominal, &mut outage);
        }
        println!("rho {rho}");
        println!(
            "unavailable {} shifts {:?} fixed exceedances {} expired ticks {}",
            outage.unavailable, outage.shifts, outage.fixed_exceedances, outage.expired_ticks
        );
        assert_eq!(
            outage.shifts.iter().sum::<usize>() + outage.unavailable,
            1000
        );
        assert_eq!(nominal.pooled[0].len(), (1000 - nominal.unavailable) * 612);
        assert_eq!(outage.pooled[0].len(), (1000 - outage.unavailable) * 301);
        nominal.report("N");
        outage.report("O");
    }
}
