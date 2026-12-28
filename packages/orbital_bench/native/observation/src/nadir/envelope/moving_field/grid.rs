//! Offline only. Compare fixed blocks separately from selected stress histories.
use super::*;
use std::time::Instant;
const ATTEMPTS: usize = 16384;

fn cells() -> Vec<Cell> {
    let mut cells = vec![];
    for p in [2, 5] {
        for v in [2, 5] {
            cells.push(Cell { p, v, ..WHITE })
        }
        for f in [5, 9] {
            for t in [60, 300, 900] {
                cells.push(Cell {
                    p,
                    v: p,
                    f,
                    t,
                    drop: 0,
                })
            }
        }
    }
    cells
}

// Differentiate a cubic Hermite interpolant of velocity. Vary the stride
// of the acceleration stencil at both ends, independently of the navigator.
fn dense(pv: &[State], i: usize, h: usize, x: f64) -> Truth {
    let [r, v, a, _] = stencil(pv, i, h);
    let [r1, v1, a1, _] = stencil(pv, i + 1, h);
    let coefficients = |y: V, z: V, d: V, e: V| {
        let delta = geometry::sub(z, y);
        [
            geometry::sub(scale(delta, 3.), add(scale(d, 2.), e)),
            geometry::sub(add(d, e), scale(delta, 2.)),
        ]
    };
    let [b, c] = coefficients(v, v1, a, a1);
    let [u, w] = coefficients(r, r1, v, v1);
    let at = |y, d, p, q| add(y, scale(add(d, scale(add(p, scale(q, x)), x)), x));
    Truth::new([
        at(r, v, u, w),
        at(v, a, b, c),
        add(a, scale(add(scale(b, 2.), scale(c, 3. * x)), x)),
        add(scale(b, 2.), scale(c, 6. * x)),
    ])
}

pub(super) fn check_arc(dir: &Path, i: usize) -> Vec<Truth> {
    let truth = arc(dir, i);
    let pv = read(&dir.join(format!("full{i}")));
    let mut peak = 0_f64;
    let mut diff = 0_f64;
    for (k, row) in truth.iter().enumerate().take(END + 1) {
        peak = peak.max(norm(row.accel) * MICRO);
        for j in 1..8 {
            let row = |h| dense(&pv, k + 4, h, j as f64 / 8.);
            let a = row(1);
            peak = peak.max(norm(a.accel) * MICRO);
            diff = diff.max(difference(a.accel, row(2).accel) * MICRO);
        }
    }
    println!("dense {i} {peak} {diff}");
    assert!(peak < 10. && diff < 0.001);
    truth
}

fn sweep(data: &ScenarioData, c: Cell, ideal: &Truth) -> (bool, Vec<u64>) {
    let start = Instant::now();
    let mut samples: [Vec<(f64, u64)>; 3] = from_fn(|_| Vec::with_capacity(ATTEMPTS));
    let mut misses = 0;
    for i in 0..ATTEMPTS {
        let seed = 7_000_000 + i as u64;
        let z = data.draws(c, seed, 3);
        let walk = data.walk(c, z[0].unwrap(), Case::Late);
        let row = match walk.acquisition_prediction([z[1].as_ref(), z[2].as_ref()]) {
            Ok(r) => r,
            Err(Refusal::Unconverged) => {
                println!("short {seed}");
                continue;
            }
            Err(e) => panic!("unexpected {e:?} at {seed}"),
        };
        let values = errors(row, ideal);
        if values.into_iter().zip(LIMITS).any(|(x, l)| x > l) {
            misses += 1;
            println!("miss {seed} {values:?}");
        }
        for (s, x) in samples.iter_mut().zip(values) {
            assert!(x.is_finite());
            s.push((x, seed))
        }
    }
    eprintln!(
        "acquisition ns/seed {}",
        start.elapsed().as_nanos() / ATTEMPTS as u128
    );
    let n = samples[0].len();
    assert!(n > 0);
    let p = misses as f64 / n as f64;
    let z = 1.6448536;
    let m = n as f64;
    let upper = (p + z * z / (2. * m) + z * ((p * (1. - p) + z * z / (4. * m)) / m).sqrt())
        / (1. + z * z / m);
    let pass = misses * 1000 <= 2 * n;
    println!("acquisition {n} {} {misses} {upper} {pass}", ATTEMPTS - n);
    let mut worst = vec![];
    for s in &mut samples {
        let rms = (s.iter().map(|(x, _)| x * x).sum::<f64>() / m).sqrt();
        s.sort_by(|x, y| x.0.total_cmp(&y.0));
        println!(
            "component {rms} {:?} {:?} {:?}",
            s[(99 * n).div_ceil(100) - 1],
            s[(999 * n).div_ceil(1000) - 1],
            s[n - 1]
        );
        worst.push(s[n - 1].1);
    }
    worst.sort_unstable();
    worst.dedup();
    (pass, worst)
}
impl Block {
    pub(super) fn hard(&self) -> bool {
        self.score.first.is_none() && self.score.unresolved == 0 && self.permissive == 0
    }
}

pub(crate) fn run() {
    let path = std::env::args().nth(2).expect("prepared force directory");
    let dir = Path::new(&path);
    let arcs: Vec<_> = (0..4).map(|i| check_arc(dir, i)).collect();
    representatives(None, &arcs);
    // Optional consecutive eight-cell slice for emulated cross-build checks.
    let slice = std::env::args().nth(3).map(|s| s.parse::<usize>().unwrap());
    assert!(slice.is_none_or(|x| x < 8));
    let mut all = [true; 16];
    let mut passed = 0;
    for (i, truth) in arcs.iter().enumerate() {
        let mut terms = [Term::default(); TERMS];
        let data = ScenarioData::new(i, &mut terms, false);
        for (k, x) in data.minutes.iter().enumerate() {
            assert_eq!(*x, truth[k * 60].state)
        }
        for (j, c) in cells().into_iter().enumerate() {
            if slice.is_some_and(|x| x != 2 * i + j / 8) {
                continue;
            }
            println!("cell {i} {j} {} {} {} {}", c.p, c.v, c.f, c.t);
            let (acquired, worst) = sweep(&data, c, &truth[180]);
            let mut nominal = Block::default();
            let mut stress = Block::default();
            let start = Instant::now();
            for seed in 8_000_000..8_000_256 {
                closed(&data, c, seed, 0, truth, &mut nominal, false);
            }
            eprintln!("closed ns/seed {}", start.elapsed().as_nanos() / 256);
            println!("nominal {nominal:?}");
            for seed in &worst {
                println!("stress seed {seed}");
                closed(&data, c, *seed, 0, truth, &mut stress, false);
            }
            println!("stress {stress:?}");
            let s = &nominal.score;
            let lower = convergence::wilson(s.execute, s.eligible)[0];
            let pass = acquired && nominal.hard() && stress.hard() && lower >= 0.95;
            println!(
                "result {i} {j} {lower} {} {} {pass}",
                nominal.hard(),
                stress.hard()
            );
            all[j] &= pass;
            passed += usize::from(pass);
        }
    }
    if slice.is_none() {
        println!("passing {passed}/64 intersection {all:?}");
    }
}
