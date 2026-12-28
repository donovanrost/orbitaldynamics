//! Offline paired comparisons. Never linked into playback.
use super::*;
use std::time::Instant;

pub(super) fn wilson(count: usize, total: usize) -> [f64; 2] {
    assert!(total > 0);
    let n = total as f64;
    let p = count as f64 / n;
    let z = 1.959963984540054;
    let half = z * ((p * (1. - p) + z * z / (4. * n)) / n).sqrt();
    [-half, half].map(|d| (p + z * z / (2. * n) + d) / (1. + z * z / n))
}

// Conditional on discordance, either direction has probability one half.
pub(super) fn exact(a: usize, b: usize) -> f64 {
    let n = a + b;
    // Scale by the central mass so large matched samples cannot
    // underflow the starting term. Count the even middle only once.
    let middle = n / 2;
    let mut mass = 1.;
    let mut total = 0.;
    let mut tail = 0.;
    for i in (0..=middle).rev() {
        total += if 2 * i == n { mass } else { 2. * mass };
        if i <= a.min(b) {
            tail += mass;
        }
        mass *= i as f64 / (n + 1 - i) as f64;
    }
    (2. * tail / total).min(1.)
}

fn prediction(n: &nav::Navigator<Host>, epoch: i64, k: usize, ideal: &Truth) -> (usize, V) {
    let t = Scenario(k as u64 * SECOND);
    let gps = epoch + t.0 as i64;
    let q = n.kinematics(gps).unwrap();
    let o = guidance::Orbit {
        tag: ScenarioEpoch(Gps(epoch)).map(q.tag).unwrap(),
        r: q.r,
        v: q.v,
        a: Some(q.a),
        j: Some(q.j),
    };
    let row = guidance::nadir::<Host>(t, Some(&o), [1., 0., 0., 0.]).unwrap();
    let age = (gps - n.estimate().unwrap().orbit.last_accepted) / nav::MINUTE;
    (age as usize, errors(row, ideal))
}

pub(super) fn failed(v: V) -> bool {
    v.into_iter().zip(LIMITS).any(|(x, limit)| x > limit)
}

fn report(name: &str, rows: &[(u64, V)]) -> (usize, f64) {
    let n = rows.len();
    let failures = rows.iter().filter(|(_, v)| failed(*v)).count();
    println!(
        "{name} n={n} failures={failures} Wilson={:?}",
        wilson(failures, n)
    );
    let mut rate = 0.;
    for (i, limit) in LIMITS.into_iter().enumerate() {
        let mut values: Vec<_> = rows.iter().map(|&(seed, v)| (v[i], seed)).collect();
        let rms = (values.iter().map(|(x, _)| x * x).sum::<f64>() / n as f64).sqrt();
        if i == 1 {
            rate = rms;
        }
        values.sort_unstable_by(|a, b| a.0.total_cmp(&b.0));
        let quantile = |p: usize| values[(n * p).div_ceil(1000) - 1].0;
        println!(
            "component {i} rms={rms} p99={} p999={} worst={:?} misses={}",
            quantile(990),
            quantile(999),
            values[n - 1],
            values.iter().filter(|(x, _)| *x > limit).count()
        );
    }
    (failures, rate)
}

fn monte_carlo() -> bool {
    const N: usize = 16384;
    let early = Truth::new(truth(120));
    let late = Truth::new(truth(180));
    let mut matched: [Vec<_>; 3] = from_fn(|_| Vec::with_capacity(N));
    let mut reached = Vec::with_capacity(N);
    let mut ages = [[0; 3]; 3];
    let mut gates = [0; 3];
    let mut scratch = nav::Scratch::default();
    let start = Instant::now();
    for seed in 1_000_000..1_000_000 + N as u64 {
        let (prior, [f1, f2]) = receiver::<2>(seed);
        let mut n = nav::Navigator::<Host>::gnss_minute();
        n.initialize(&prior).unwrap();
        let first = n.step(f1.tag, Some(&f1), &mut scratch);
        let e = prediction(&n, prior.tag, 120, &early);
        let second = n.step(f2.tag, Some(&f2), &mut scratch);
        let l = prediction(&n, prior.tag, 180, &late);
        let available = n.estimate().unwrap().accepted == 2;
        if available {
            reached.push((seed, l.1));
        }
        n.initialize(&nav::Prior {
            tag: f1.tag,
            last_accepted: f1.tag,
            state: f1.value,
            ..prior
        })
        .unwrap();
        let restarted = n.step(f2.tag, Some(&f2), &mut scratch);
        let d = prediction(&n, prior.tag, 180, &late);
        for (count, r) in gates.iter_mut().zip([first, second, restarted]) {
            assert!(matches!(
                r.status,
                nav::Status::Accepted | nav::Status::InnovationGate
            ));
            *count += usize::from(r.status == nav::Status::InnovationGate);
        }
        for (i, (age, v)) in [e, l, d].into_iter().enumerate() {
            ages[i][age - 1] += 1;
            if available && restarted.status == nav::Status::Accepted {
                assert_eq!(age, 1);
                matched[i].push((seed, v));
            }
            if failed(v) {
                println!(
                    "MC exceed seed={seed} arm={i} age_minutes={age} errors={v:?} reached_L={available} matched={}",
                    available && restarted.status == nav::Status::Accepted
                );
            }
        }
    }
    println!(
        "MC {} ns/seed attempted={N} gates={gates:?} ages={ages:?} unavailable={}",
        start.elapsed().as_nanos() / N as u128,
        N - reached.len()
    );
    let mut pass = report("reached L", &reached).0 * 1000 <= 2 * reached.len();
    let [e, l, d] =
        [0, 1, 2].map(|i| report(["matched E", "matched L", "matched D"][i], &matched[i]).1);
    for (i, j) in [(2, 1), (0, 1), (0, 2)] {
        let mut discord = [0, 0];
        for ((_, x), (_, y)) in matched[i].iter().zip(&matched[j]) {
            if failed(*x) != failed(*y) {
                discord[usize::from(failed(*y))] += 1;
            }
        }
        let [a, b] = discord;
        let p = exact(a, b);
        println!("paired {i}/{j} discordant={discord:?} p={p}");
        if j == 1 {
            pass &= a > b && p < 0.01;
        }
    }
    println!(
        "D/E RMS ratio {} geometry flag {}",
        d / e,
        (d / e - 1.).abs() > 0.05
    );
    pass && l < e && l < d
}

pub(super) fn study() {
    let mut pass = monte_carlo();
    for start in [0, 2_000_000] {
        for case in [Case::Nominal, Case::Late] {
            let mut score = Score::default();
            for seed in start..start + 256 {
                run(seed, case, &mut score, None);
            }
            let lower = wilson(score.execute, score.eligible)[0];
            println!("{start} {case:?} {score:?} Wilson lower={lower}");
            assert_eq!(score.unresolved, 0);
            if case == Case::Late {
                pass &= lower >= 0.95 && score.first.is_none();
            } else if start == 0 {
                assert_eq!(score.misses, [0, 2, 0]);
                assert_eq!((score.execute, score.checks), (256, 41472));
            }
        }
    }
    println!("Scientific screens pass={pass}");
}

#[test]
fn paired_tails() {
    assert_eq!(exact(0, 0), 1.);
    assert!((exact(1, 7) - 18. / 256.).abs() < 1e-15);
    assert_eq!(exact(2000, 2000), 1.);
    assert_eq!(exact(7, 1), exact(1, 7));
    assert!((wilson(256, 256)[0] - 0.985216).abs() < 1e-6);
}
