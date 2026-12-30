//! Paired offline receiver trials. Ground PV enters only synthesis and scoring.
use super::*;
mod diagnostics;
mod forces;
use nav::gravity::{Cache, Term};
use nav::{
    MINUTE, State, Status,
    correlated::{Augmented, Receiver, Workspace},
};
use std::path::Path;

fn read(file: &Path) -> Vec<State> {
    let bytes = fs::read(file).unwrap();
    assert_eq!(bytes.len() % 48, 0);
    bytes
        .as_chunks::<48>()
        .0
        .iter()
        .map(|r| from_fn(|i| f64::from_le_bytes(r[i * 8..][..8].try_into().unwrap())))
        .collect()
}

fn arc(dir: &Path, index: usize) -> Vec<Truth> {
    let pv = read(&dir.join(format!("full{index}")));
    assert_eq!(pv.len(), 1809);
    let mut peak = [0_f64; 3];
    let mut floor = Vec::new();
    let rows = (4..=1804)
        .map(|i| {
            let row = |h| stencil(&pv, i, h);
            let raw = row(1);
            floor.push(diagnostics::field_error(raw));
            let (x, y) = (Truth::new(raw), Truth::new(row(2)));
            for (m, d) in peak.iter_mut().zip([
                norm(rotation(x.rtn, y.rtn)),
                difference(x.rate, y.rate),
                difference(x.accel, y.accel),
            ]) {
                *m = m.max(d * MICRO);
            }
            x
        })
        .collect();
    for (a, b) in [(120, 120), (180, 180), (1200, 1500), (1200, 1800)] {
        let k = (a..=b)
            .max_by(|&i, &j| floor[i][1].total_cmp(&floor[j][1]))
            .unwrap();
        let peak: State = from_fn(|j| (a..=b).map(|i| floor[i][j].abs()).fold(0., f64::max));
        eprintln!(
            "field {index} {a} {b} {k} {} first {:?}",
            values(&peak),
            (a..=b).find(|&i| floor[i][1] > 1.)
        );
    }
    eprintln!("arc {index} stencil {peak:?}");
    assert!(peak.into_iter().zip(LIMITS).all(|(v, l)| v <= l * 0.01));
    rows
}

#[derive(Clone, Copy)]
struct Cell {
    p: u32,
    v: u32,
    f: u32,
    t: u32,
    drop: u32,
}
impl Cell {
    fn sigma(self) -> [f64; 2] {
        [self.p as f64 / 1000., self.v as f64 / 100000.]
    }
    fn rho(self) -> f64 {
        if self.f == 0 {
            0.
        } else {
            (-60. / self.t as f64).exp()
        }
    }
    fn sample(self, seed: u64, truth: impl Fn(usize) -> State, n: usize) -> Vec<Option<State>> {
        let mut rng = Random(seed);
        let mut loss = Random(seed + 10_000_000);
        let mut b = [0.; 6];
        let rho = self.rho();
        let f = self.f as f64 / 10.;
        let sigma = self.sigma();
        (0..n)
            .map(|k| {
                let x = truth(k);
                let z = from_fn(|i| {
                    let innovation = rng.normal();
                    b[i] = if k == 0 {
                        innovation
                    } else {
                        rho * b[i] + (1. - rho * rho).sqrt() * innovation
                    };
                    x[i] + sigma[i / 3] * (f.sqrt() * b[i] + (1. - f).sqrt() * rng.normal())
                });
                (k == 0 || (loss.draw() + 1.) * 50. >= self.drop as f64).then_some(z)
            })
            .collect()
    }
}
#[derive(Clone, Copy)]
struct Model<'a> {
    cache: Cache<'a>,
    sigma: [f64; 2],
    gm: Option<Receiver>,
}
impl<'a> Model<'a> {
    fn new(c: Cell, name: &str) -> Self {
        let d = |r: f64| (1. + r) / (1. - r);
        let (lo, hi) = (d((-1_f64).exp()), d((-1_f64 / 15.).exp()));
        let mid = (lo * hi).sqrt();
        let mut sigma = c.sigma();
        let gm = match name {
            "G" => Some(Receiver {
                white: sigma,
                stationary: sigma.map(|s| s * (0.9 * (hi / lo).sqrt()).sqrt()),
                rho: (mid - 1.) / (mid + 1.),
            }),
            "M" if c.f > 0 => Some(Receiver {
                white: sigma.map(|s| s * (1. - c.f as f64 / 10.).sqrt()),
                stationary: sigma.map(|s| s * (c.f as f64 / 10.).sqrt()),
                rho: c.rho(),
            }),
            "O" => {
                sigma = sigma.map(|s| s * (1. + 0.9 * (hi - 1.)).sqrt());
                None
            }
            "W" | "M" => None,
            _ => unreachable!(),
        };
        Self {
            sigma,
            gm,
            cache: Cache::default(),
        }
    }
    fn start(self, k: usize, z: State, edit: bool) -> Filter<'a> {
        let tag = k as i64 * MINUTE;
        if let Some(g) = self.gm {
            return Filter::Bias(Augmented::configured(tag, z, g, edit, self.cache).unwrap());
        }
        let mut n = nav::Navigator::candidate(self.cache, edit);
        let mut factor = [0.; 21];
        let mut covariance = [[0.; 6]; 6];
        for i in 0..6 {
            let s = self.sigma[i / 3];
            factor[i * (i + 3) / 2] = s;
            covariance[i][i] = s * s;
        }
        n.initialize(&nav::Prior {
            tag,
            last_accepted: tag,
            state: z,
            factor,
        })
        .unwrap();
        Filter::White(n, covariance)
    }
}

#[derive(Default)]
struct Work {
    white: nav::Scratch,
    bias: Workspace,
}
#[derive(Clone, Copy)]
#[allow(clippy::large_enum_variant)] // Copy the causal state at a branch without heap allocation.
enum Filter<'a> {
    White(nav::Navigator<Host, Cache<'a>>, nav::Matrix),
    Bias(Augmented<Host, Cache<'a>>),
}
impl<'a> Filter<'a> {
    fn nav(&self) -> &nav::Navigator<Host, Cache<'a>> {
        match self {
            Self::White(n, _) => n,
            Self::Bias(n) => n.navigator(),
        }
    }
    fn prior(&self) -> nav::Prior {
        self.nav().estimate().unwrap().orbit
    }
    fn step(&mut self, k: usize, z: Option<State>, s: &mut Work) -> nav::Report {
        let tag = k as i64 * MINUTE;
        let r = match self {
            Self::White(n, covariance) => n.step(
                tag,
                z.map(|value| nav::Fix {
                    tag,
                    value,
                    covariance: *covariance,
                })
                .as_ref(),
                &mut s.white,
            ),
            Self::Bias(n) => n.step(tag, z.as_ref(), &mut s.bias),
        };
        assert!(matches!(
            r.status,
            Status::Accepted
                | Status::InnovationGate
                | Status::Missing
                | Status::Expired
                | Status::RestartRequired
        ));
        r
    }
    fn reference(&self, k: usize) -> Reference {
        let t = Scenario(k as u64 * SECOND);
        let q = self.nav().kinematics(t.0 as i64).unwrap();
        let o = guidance::Orbit {
            tag: ScenarioEpoch(Gps(0)).map(q.tag).unwrap(),
            r: q.r,
            v: q.v,
            a: Some(q.a),
            j: Some(q.j),
        };
        guidance::nadir::<Host>(t, Some(&o), [1., 0., 0., 0.]).unwrap()
    }
}

fn consistency(model: Model, c: Cell, truth: impl Fn(usize, usize) -> State, base: u64) -> String {
    let mut s = Work::default();
    let mut nees = 0.;
    let mut nis = 0.;
    let mut mse = [0.; 6];
    let mut var = [0.; 6];
    for i in 0..1000 {
        let z = c.sample(base + i as u64, |k| truth(i, k), 11);
        let mut n = model.start(0, z[0].unwrap(), false);
        for (k, &fix) in z.iter().enumerate().skip(1) {
            let r = n.step(k, fix, &mut s);
            assert_eq!(r.status, Status::Accepted);
            if k == 5 {
                nis += r.nis.unwrap();
            }
        }
        let p = n.prior();
        let mut w = [0.; 6];
        for j in 0..6 {
            let a = j * (j + 1) / 2;
            let l = &p.factor[a..=a + j];
            let e = p.state[j] - truth(i, 10)[j];
            mse[j] += e * e;
            var[j] += l.iter().map(|v| v * v).sum::<f64>();
            w[j] = (e - l.iter().zip(w).take(j).map(|(x, y)| x * y).sum::<f64>()) / l[j];
            nees += w[j] * w[j];
        }
    }
    let ratios: State = from_fn(|j| mse[j] / var[j]);
    format!("{} {} {}", nees / 1000., nis / 1000., values(&ratios))
}
fn values(v: &[f64]) -> String {
    v.iter().map(f64::to_string).collect::<Vec<_>>().join(" ")
}

pub fn run() {
    let args: Vec<_> = std::env::args().collect();
    let dir = Path::new(&args[2]);
    if args.get(3).map(String::as_str) == Some("forces") {
        return forces::score(dir);
    }
    let arcs: Vec<_> = (0..4).map(|i| arc(dir, i)).collect();
    let mut storage = [[Term::default(); 231]; 4];
    let fields: Vec<_> = storage
        .iter_mut()
        .enumerate()
        .filter_map(|(i, terms)| {
            let degree = args.get(4)?.parse::<usize>().unwrap();
            Some(forces::square(dir, i, degree, terms))
        })
        .collect();
    let configured = |i: usize, c, name: &str| Model {
        cache: fields.get(i).map(Cache::new).unwrap_or_default(),
        ..Model::new(c, name)
    };
    for (i, truth) in arcs.iter().enumerate() {
        for name in ["W", "O", "G", "M"] {
            let c = Cell {
                p: 5,
                v: 5,
                f: 9,
                t: 900,
                drop: 0,
            };
            diagnostics::challenges(configured(i, c, name), truth, c);
        }
    }
    let control = read(&dir.join("control"));
    for (f, t) in [(0, 0), (9, 60), (9, 300), (9, 900)] {
        let c = Cell {
            p: 5,
            v: 5,
            f,
            t,
            drop: 0,
        };
        for name in ["W", "O", "G", "M"] {
            println!(
                "control {name} {t} {}",
                consistency(
                    Model::new(c, name),
                    c,
                    |i, k| control[i * 11 + k],
                    6_000_000
                )
            );
        }
    }
    let Some(grid) = args.get(3) else { return };
    for line in fs::read_to_string(grid).unwrap().lines() {
        let mut words = line.split_whitespace();
        let name = words.next().unwrap();
        let [i, p, v, f, t, drop]: [u32; 6] = from_fn(|_| words.next().unwrap().parse().unwrap());
        let c = Cell { p, v, f, t, drop };
        let model = configured(i as usize, c, name);
        let truth = &arcs[i as usize];
        let mut s = Work::default();
        let mut cal: [Calibration; 7] = from_fn(|_| Calibration::default());
        let check = if drop == 0 {
            consistency(model, c, |_, k| truth[k * 60].state, 5_000_000)
        } else {
            String::from("NaN NaN NaN NaN NaN NaN NaN NaN")
        };
        eprintln!("job {line}");
        let acq = acquisition(model, c, truth, &mut s, &mut cal[0]);
        let histories = long(model, c, truth, &mut s, &mut cal[1..]);
        println!("cell {line} {check} {acq} {histories}");
        for (bin, stats) in cal.iter().enumerate() {
            println!("cal {line} {bin} {}", stats.report());
        }
    }
}

#[derive(Default)]
struct Screen {
    available: usize,
    failed: usize,
    counts: [usize; 3],
    peak: V,
    worst: [u64; 3],
}
impl Screen {
    fn add(&mut self, seed: u64, v: V) {
        self.failed += usize::from(convergence::failed(v));
        for i in 0..3 {
            assert!(v[i].is_finite());
            self.counts[i] += usize::from(v[i] > LIMITS[i]);
            if v[i] > self.peak[i] {
                self.worst[i] = seed;
                self.peak[i] = v[i];
            }
        }
    }
    fn report(&self, total: usize) -> String {
        format!(
            "{} {} {} {} {} {} {} {} {} {}",
            self.available,
            self.failed,
            self.counts[0],
            self.counts[1],
            self.counts[2],
            values(&self.peak),
            self.worst[0],
            self.worst[1],
            self.worst[2],
            values(&convergence::wilson(self.available, total))
        )
    }
}

#[derive(Default)]
struct Calibration {
    n: usize,
    actual: [f64; 2],
    predicted: [f64; 2],
    inside: [[usize; 6]; 2],
}
impl Calibration {
    fn add(&mut self, p: nav::Prior, ideal: &Truth, cache: Cache<'_>) {
        let residual = |state| {
            let mut n = nav::Navigator::<Host>::candidate(cache, true);
            n.initialize(&nav::Prior { state, ..p }).unwrap();
            let q = n.kinematics(p.tag).unwrap();
            let t = Scenario(p.tag as u64);
            let o = guidance::Orbit {
                tag: ScenarioEpoch(Gps(0)).map(q.tag).unwrap(),
                r: q.r,
                v: q.v,
                a: Some(q.a),
                j: Some(q.j),
            };
            let r = guidance::nadir::<Host>(t, Some(&o), [1., 0., 0., 0.]).unwrap();
            let rot = rotation(axes(r.attitude), ideal.rtn);
            let rate = geometry::sub(r.rate_inertial_rad_s.vector().0, ideal.rate);
            [rot[0], rot[1], rot[2], rate[0], rate[1], rate[2]]
        };
        let e = residual(p.state);
        let mut jl = [[0.; 6]; 6];
        for i in 0..6 {
            let h = if i < 3 { 1e-3 } else { 1e-6 };
            let pair = [h, -h].map(|d| {
                let mut x = p.state;
                x[i] += d;
                residual(x)
            });
            for j in 0..6 {
                let deriv = (pair[0][j] - pair[1][j]) / (2. * h);
                for k in 0..=i {
                    jl[j][k] += deriv * p.factor[i * (i + 1) / 2 + k];
                }
            }
        }
        self.n += 1;
        for i in 0..6 {
            let var = jl[i].iter().map(|x| x * x).sum::<f64>();
            let err = e[i] * e[i];
            self.actual[i / 3] += err;
            self.predicted[i / 3] += var;
            self.inside[0][i] += usize::from(err <= var);
            self.inside[1][i] += usize::from(err <= 9. * var);
        }
    }
    fn report(&self) -> String {
        let mut out = self.n.to_string();
        for i in 0..2 {
            out.push_str(&format!(" {}", (self.actual[i] / self.predicted[i]).sqrt()));
        }
        for count in self.inside.iter().flatten() {
            out.push_str(&format!(" {count}"));
        }
        out
    }
}

fn acquisition(
    model: Model,
    c: Cell,
    truth: &[Truth],
    s: &mut Work,
    cal: &mut Calibration,
) -> String {
    let mut l = Screen::default();
    let mut matched = 0;
    let mut ss = [[0.; 3]; 3];
    let mut discord = [[0; 2]; 3];
    let mut misses = [0; 3];
    for seed in 3_000_000..3_016_384 {
        let z = c.sample(seed, |k| truth[k * 60].state, 3);
        let mut n = model.start(0, z[0].unwrap(), true);
        if n.step(1, z[1], s).status != Status::Accepted {
            continue;
        }
        let early = errors(n.reference(120), &truth[120]);
        if n.step(2, z[2], s).status != Status::Accepted {
            continue;
        }
        l.available += 1;
        let late = errors(n.reference(180), &truth[180]);
        l.add(seed, late);
        assert_eq!(n.step(3, None, s).status, Status::Missing);
        cal.add(n.prior(), &truth[180], model.cache);
        let mut restart = model.start(1, z[1].unwrap(), true);
        if restart.step(2, z[2], s).status != Status::Accepted {
            continue;
        }
        let rows = [early, late, errors(restart.reference(180), &truth[180])];
        for (arm, row) in rows.iter().enumerate() {
            if (row[1] / LIMITS[1] - 1.).abs() < 1e-8 {
                eprintln!("near rate seed={seed} arm={arm} value={}", row[1]);
            }
        }
        matched += 1;
        let failed = rows.map(convergence::failed);
        for i in 0..3 {
            misses[i] += usize::from(failed[i]);
            for j in 0..3 {
                ss[i][j] += rows[i][j] * rows[i][j];
            }
        }
        for (counts, (a, b)) in discord.iter_mut().zip([(1, 2), (1, 0), (0, 2)]) {
            if failed[a] != failed[b] {
                counts[usize::from(failed[b])] += 1;
            }
        }
    }
    let mut out = format!("{} {matched}", l.report(16384));
    for i in 0..3 {
        out.push_str(&format!(
            " {} {}",
            misses[i],
            values(&ss[i].map(|x| (x / matched as f64).sqrt()))
        ));
    }
    for [a, b] in discord {
        out.push_str(&format!(" {a} {b} {}", convergence::exact(a, b)));
    }
    out
}

fn observe(
    n: &Filter,
    k: usize,
    truth: &[Truth],
    peak: &mut V,
    first: &mut Option<(usize, usize)>,
) {
    let errors = errors(n.reference(k), &truth[k]);
    if convergence::failed(errors) {
        first.get_or_insert((k, k - (n.prior().last_accepted / MINUTE) as usize * 60));
    }
    for (m, e) in peak.iter_mut().zip(errors) {
        assert!(e.is_finite());
        *m = m.max(e);
    }
}

fn long(model: Model, c: Cell, truth: &[Truth], s: &mut Work, cal: &mut [Calibration]) -> String {
    let mut nominal = Screen::default();
    let mut outage = Screen::default();
    let mut rms = [0.; 2];
    let mut coasted = 0;
    let mut expired = 0;
    let mut edits = 0;
    let mut first = [None; 2];
    for seed in 4_000_000..4_001_000 {
        let z = c.sample(seed, |k| truth[60 * k].state, 31);
        let mut n = model.start(0, z[0].unwrap(), true);
        let mut last = n;
        let mut peak = [0.; 3];
        for (k, &fix) in z.iter().enumerate().skip(1) {
            if k > 20 && n.nav().kinematics(k as i64 * MINUTE).is_ok() {
                observe(&n, k * 60, truth, &mut peak, &mut first[0]);
            }
            let r = n.step(k, fix, s);
            edits += usize::from(r.status == Status::InnovationGate);
            if r.status == Status::Expired {
                expired += 1;
                break;
            }
            if k <= 20 && r.status == Status::Accepted {
                last = n;
            }
            if k >= 20 {
                let end = if k == 30 { 1800 } else { 60 * k + 59 };
                let expiry = (n.prior().last_accepted / MINUTE + 5) as usize * 60;
                for t in 60 * k..=end.min(expiry) {
                    observe(&n, t, truth, &mut peak, &mut first[0]);
                }
                if k == 30 {
                    nominal.available += 1;
                }
            }
        }
        nominal.add(seed, peak);
        let start = (last.prior().tag / MINUTE) as usize;
        if start + 5 < 20 {
            continue;
        }
        outage.available += usize::from(start == 20);
        coasted += 1;
        let mut peak = [0.; 3];
        for (age, bin) in cal.iter_mut().enumerate() {
            let k = start + age;
            if age > 0 {
                assert_eq!(last.step(k, None, s).status, Status::Missing);
            }
            bin.add(last.prior(), &truth[k * 60], model.cache);
            for t in 60 * k..=60 * k + if age == 5 { 0 } else { 59 } {
                observe(&last, t, truth, &mut peak, &mut first[1]);
            }
        }
        let end = (start + 5) * 60;
        for (j, (&v, x)) in last.prior().state.iter().zip(truth[end].state).enumerate() {
            rms[j / 3] += ((v - x) * 1000.).powi(2);
        }
        assert!(matches!(
            last.nav().kinematics((start + 5) as i64 * MINUTE + 1),
            Err(nav::Unusable::Expired)
        ));
        assert_eq!(
            last.step(start + 6, z[start + 6], s).status,
            Status::Expired
        );
        assert_eq!(
            last.step(start + 7, z[start + 7], s).status,
            Status::RestartRequired
        );
        outage.add(seed, peak);
    }
    let [(nt, na), (ot, oa)] = first.map(|x| x.unwrap_or((0, 0)));
    format!(
        "{} {} {coasted} {expired} {edits} {} {nt} {na} {ot} {oa}",
        nominal.report(1000),
        outage.report(1000),
        values(&rms.map(|x| (x / coasted as f64).sqrt()))
    )
}

fn stencil(pv: &[State], i: usize, h: usize) -> [V; 4] {
    let v = |j: usize| from_fn(|k| pv[j][3 + k]);
    let diff = |d| geometry::sub(v(i + d), v(i - d));
    let second = |d| geometry::sub(geometry::sub(v(i + d), v(i)), geometry::sub(v(i), v(i - d)));
    let stencil = |x, y, c| scale(geometry::sub(scale(x, c), y), 1. / (12. * h as f64));
    [
        from_fn(|k| pv[i][k]),
        v(i),
        stencil(diff(h), diff(2 * h), 8.),
        scale(stencil(second(h), second(2 * h), 16.), 1. / h as f64),
    ]
}
pub(crate) mod moving_field;
