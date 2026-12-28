//! Fixed-state attribution and independent one-minute transport trials.
use super::*;
use geometry::{dot, sub};
use nav::gravity::{Cache, Field, Term};

type Axes = [V; 3];
const LEVELS: [(usize, usize); 13] = [
    (2, 0),
    (3, 0),
    (4, 0),
    (6, 0),
    (20, 0),
    (2, 2),
    (3, 3),
    (4, 4),
    (6, 6),
    (8, 8),
    (12, 12),
    (16, 16),
    (20, 20),
];
const ID: Axes = [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]];

fn numbers(path: &Path) -> Vec<f64> {
    let bytes = fs::read(path).unwrap();
    assert_eq!(bytes.len() % 8, 0);
    bytes
        .as_chunks::<8>()
        .0
        .iter()
        .map(|x| f64::from_le_bytes(*x))
        .collect()
}

// Rows contain rotation, inertial Hessian, total, Sun, Moon, drag,
// radiation pressure and the 13 ground field accelerations in LEVELS order.
type Row = [V; 24];
pub(super) fn rows(dir: &Path, i: usize) -> Vec<Row> {
    let data = numbers(&dir.join(format!("terms{i}")));
    assert_eq!(data.len(), 1809 * 72);
    data.as_chunks::<72>()
        .0
        .iter()
        .map(|r| from_fn(|i| from_fn(|j| r[3 * i + j])))
        .collect()
}
fn matrix(r: &Row) -> Axes {
    [r[0], r[1], r[2]]
}

fn field<'a>(dir: &Path, axes: Axes, level: usize, terms: &'a mut [Term]) -> Field<'a> {
    let data = numbers(&dir.join("coefficients"));
    let (n, m) = LEVELS[level];
    Field::prepare::<Host>(
        n,
        m,
        data[0],
        data[1],
        0,
        axes,
        data[2..].as_chunks::<2>().0,
        terms,
    )
    .unwrap()
}

pub(super) fn square<'a>(dir: &Path, i: usize, n: usize, terms: &'a mut [Term]) -> Field<'a> {
    let axes = numbers(&dir.join(format!("axes{i}")));
    field(
        dir,
        from_fn(|a| from_fn(|b| axes[a * 3 + b])),
        LEVELS.iter().position(|&nm| nm == (n, n)).unwrap(),
        terms,
    )
}

fn derivative(h: usize, f: impl Fn(isize) -> V) -> V {
    let d = |i| sub(f(i), f(-i));
    let k = h as isize;
    scale(sub(scale(d(k), 8.), d(2 * k)), 1. / (12. * h as f64))
}

#[derive(Default)]
struct Peak {
    max: [f64; 12],
    first: Option<usize>,
    time: usize,
    signed: f64,
}
impl Peak {
    fn add(&mut self, t: usize, x: [V; 4], y: [V; 4], limit: f64) {
        let a = Truth::new(x);
        let b = Truth::new(y);
        let da = sub(x[2], y[2]);
        let dj = sub(x[3], y[3]);
        let [r, s, n] = b.rtn.map(|e| dot(e, da));
        let [jr, js, jn] = b.rtn.map(|e| dot(e, dj));
        let rate = sub(a.rate, b.rate);
        let radial = n / dot(y[1], b.rtn[1]);
        if x[..2] == y[..2] {
            assert!(norm(sub(rate, scale(b.rtn[0], radial))) < 1e-16)
        }
        let values = [
            norm(rotation(a.rtn, b.rtn)) * MICRO,
            norm(rate) * MICRO,
            difference(a.accel, b.accel) * MICRO,
            norm(da),
            norm(dj),
            r,
            s,
            n,
            jr,
            js,
            jn,
            radial * MICRO,
        ];
        if values[1] > self.max[1] {
            self.time = t;
            self.signed = radial * MICRO;
        }
        if values[1] > limit {
            self.first.get_or_insert(t);
        }
        for (m, v) in self.max.iter_mut().zip(values) {
            assert!(v.is_finite());
            *m = m.max(v.abs());
        }
    }
    fn print(&self, i: usize, name: &str) {
        println!(
            "{i} {name} {} {} {} {}",
            self.time,
            self.first.map_or(-1, |x| x as i64),
            self.signed,
            values(&self.max)
        )
    }
}

fn prior(tag: i64, state: State) -> nav::Prior {
    let mut factor = [0.; 21];
    for i in [0, 2, 5, 9, 14, 20] {
        factor[i] = 1e-5
    }
    nav::Prior {
        tag,
        last_accepted: tag,
        state,
        factor,
    }
}

fn raw(k: nav::Kinematics) -> [V; 4] {
    [k.r, k.v, k.a, k.j]
}

fn baseline(state: State) -> [V; 4] {
    let mut n = nav::Navigator::<Host>::gnss_minute();
    n.initialize(&prior(0, state)).unwrap();
    raw(n.kinematics(0).unwrap())
}

fn attribution(dir: &Path, i: usize, pv: &[State], rows: &[Row], truth: &[[V; 4]]) {
    let mut storage = [Term::default(); 231];
    let f = field(dir, ID, 0, &mut storage);
    let terms: Vec<_> = pv
        .iter()
        .zip(rows)
        .map(|(&state, row)| {
            let [r, _, k0, _] = baseline(state);
            let constants = f.acceleration::<Host>(r, ID);
            let mut out = [
                k0, constants, row[11], row[15], row[23], row[7], row[8], row[9], row[10],
            ];
            for k in (1..=4).rev() {
                out[k] = sub(out[k], out[k - 1]);
            }
            out
        })
        .collect();
    let mut peaks: [Peak; 9] = from_fn(|_| Peak::default());
    let mut checks: [Peak; 3] = from_fn(|_| Peak::default());
    let mut closure = 0_f64;
    for (t, &ideal) in truth.iter().enumerate() {
        let k = t + 4;
        let row = rows[k];
        let [r, v, _, _] = ideal;
        let total = row[6];
        if t == 1200 {
            let [_, tangent, normal] = Truth::new(ideal).rtn;
            let rate = terms[k][1..]
                .iter()
                .map(|&a| dot(normal, a) / dot(tangent, v) * MICRO)
                .collect::<Vec<_>>();
            eprintln!("arc {i} signed contributions at {t} s {}", values(&rate));
        }
        let mut sum = terms[k][0];
        for (l, peak) in peaks.iter_mut().enumerate().skip(1) {
            let a = terms[k][l];
            let jerk = |h| derivative(h, |d| terms[k.checked_add_signed(d).unwrap()][l]);
            let x = [r, v, a, jerk(1)];
            checks[0].add(t, x, [r, v, a, jerk(2)], 0.01);
            peak.add(
                t,
                x,
                [r, v, [0.; 3], [0.; 3]],
                if l >= 5 { 0.05 } else { 0.2 },
            );
            sum = add(sum, a);
        }
        closure = closure.max(difference(sum, total));
        let j = |idx: usize| derivative(1, |d| rows[k.checked_add_signed(d).unwrap()][idx]);
        checks[1].add(t, [r, v, total, j(6)], ideal, 0.01);
        // B = Mᵀ M'. For inertial Hessian H, jerk is H(v+B r) − B a.
        let m = matrix(&row);
        let md: Axes = from_fn(|l| derivative(1, |d| rows[k.checked_add_signed(d).unwrap()][l]));
        let b = |u| from_fn(|l| (0..3).map(|a| m[a][l] * dot(md[a], u)).sum());
        let gravity = row[23];
        let analytic = sub(from_fn(|l| dot(row[3 + l], add(v, b(r)))), b(gravity));
        checks[2].add(t, [r, v, gravity, analytic], [r, v, gravity, j(23)], 0.01);
    }
    println!("{i} closure {closure}");
    assert!(closure <= 1e-14);
    for (name, p) in ["stencil", "velocity", "analytic"].iter().zip(checks) {
        p.print(i, name);
        assert!(p.max[1] <= 0.01 && p.max[2] <= 0.001);
    }
    for (l, name) in [
        "base",
        "constants",
        "pole",
        "zonal",
        "orders",
        "sun",
        "moon",
        "drag",
        "srp",
    ]
    .iter()
    .enumerate()
    .skip(1)
    {
        peaks[l].print(i, name);
        if l >= 5 {
            assert!(peaks[l].max[1] <= 0.05)
        }
    }
}

// Independent direct field RK4 comparison, one second per step. The
// central jerk difference moves the position and the terrestrial axes.
fn direct(f: &Field, t: f64, r: V, v: V) -> [V; 4] {
    let a = |h| f.acceleration::<Host>(add(r, scale(v, h)), f.rotation(t + h));
    [r, v, a(0.), scale(sub(a(0.01), a(-0.01)), 50.)]
}
fn advance(f: &Field, t: f64, [r, v, a, _]: [V; 4]) -> [V; 4] {
    let mid = f.rotation(t + 0.5);
    let b = f.acceleration::<Host>(add(r, scale(v, 0.5)), mid);
    let c = f.acceleration::<Host>(add(add(r, scale(v, 0.5)), scale(a, 0.25)), mid);
    let d = f.acceleration::<Host>(add(add(r, v), scale(b, 0.5)), f.rotation(t + 1.));
    direct(
        f,
        t + 1.,
        add(add(r, v), scale(add(add(a, b), c), 1. / 6.)),
        add(v, scale(add(add(a, d), scale(add(b, c), 2.)), 1. / 6.)),
    )
}

pub(super) fn score(dir: &Path) {
    for i in 0..4 {
        let pv = read(&dir.join(format!("full{i}")));
        let data = rows(dir, i);
        let truth: Vec<_> = (4..=1804).map(|k| stencil(&pv, k, 1)).collect();
        attribution(dir, i, &pv, &data, &truth);
        for level in 0..=LEVELS.len() {
            let mut table = [Term::default(); 231];
            let f = field(dir, matrix(&data[4]), level.saturating_sub(1), &mut table);
            let cache = if level == 0 {
                Cache::default()
            } else {
                Cache::new(&f)
            };
            let mut nav = nav::Navigator::<Host>::candidate(cache, true);
            let mut check = 0_f64;
            let mut rotation_error = 0_f64;
            let mut fixed = Peak::default();
            let mut trunc = Peak::default();
            let mut transport = Peak::default();
            let mut ideal = Peak::default();
            let mut join = Peak::default();
            for (t, &reference) in truth.iter().enumerate() {
                let row = &data[t + 4];
                let [r, v, _, _] = reference;
                let time = t as f64;
                let x = if level == 0 {
                    baseline(pv[t + 4])
                } else {
                    let a = f.acceleration::<Host>(r, matrix(row));
                    check = check.max(difference(a, row[10 + level]));
                    rotation_error =
                        rotation_error.max(norm(rotation(f.rotation(time), matrix(row))));
                    direct(&f, time, r, v)
                };
                fixed.add(t, x, reference, 0.2);
                let ground = |l: usize| {
                    [
                        r,
                        v,
                        row[l],
                        derivative(1, |d| data[(t + 4).checked_add_signed(d).unwrap()][l]),
                    ]
                };
                if level > 0 {
                    trunc.add(t, ground(10 + level), ground(23), 0.2);
                }
            }
            assert!(check <= 1e-14);
            for start in (0..1800).step_by(60) {
                let tag = start as i64 * 1_000_000_000;
                nav.initialize(&prior(tag, pv[start + 4])).unwrap();
                let [r, v, _, _] = truth[start];
                let mut full = direct(&f, start as f64, r, v);
                for (t, &reference) in truth.iter().enumerate().skip(start).take(61) {
                    let now = t as i64 * 1_000_000_000;
                    let x = raw(nav.kinematics(now).unwrap());
                    transport.add(t, x, reference, 0.25);
                    ideal.add(t, if level == 0 { x } else { full }, reference, 0.25);
                    if t == start + 60 {
                        assert_eq!(
                            nav.step(now, None, &mut nav::Scratch::default()).status,
                            Status::Missing
                        );
                        let y = raw(nav.kinematics(now).unwrap());
                        for l in 0..2 {
                            assert_eq!(x[l].map(f64::to_bits), y[l].map(f64::to_bits));
                        }
                        join.add(t, x, y, 0.01);
                    } else if level > 0 {
                        full = advance(&f, t as f64, full)
                    }
                }
            }
            println!("{i} check{level} {check} {rotation_error} {}", f.bytes());
            for (name, p) in [
                ("fixed", &fixed),
                ("trunc", &trunc),
                ("transport", &transport),
                ("ideal", &ideal),
                ("join", &join),
            ] {
                p.print(i, &format!("{name}{level}"));
            }
            assert!(join.max[1] <= 0.01 && join.max[2] <= 0.001);
        }
    }
}
