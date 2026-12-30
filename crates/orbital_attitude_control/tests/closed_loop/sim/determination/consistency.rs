use super::*;
use orbital_foundation_rotation::{Quaternion, Vector3};

// Independent LDLᵀ whitening of the scorer's local error.
fn nees(s: &State, q: Quaternion, bias: Vector3) -> [f64; 2] {
    let [w, x, y, z] = s.q.0;
    let [a, x, y, z] = product(Quaternion([w, -x, -y, -z]), q).0;
    let n = norm(Vector3([x, y, z]));
    let scale = if n == 0. {
        2.
    } else {
        2. * n.atan2(a.abs()).copysign(a) / n
    };
    let [i, j, k] = diff(bias, s.bias).0;
    let mut error = [scale * x, scale * y, scale * z, i, j, k];
    let mut p = s.p;
    let mut sum = 0.;
    let mut attitude = 0.;
    for i in 0..6 {
        let pivot = p[i][i];
        assert!(pivot > 0. && pivot.is_finite());
        sum += error[i] * error[i] / pivot;
        if i == 2 {
            attitude = sum;
        }
        for j in i + 1..6 {
            let l = p[j][i] / pivot;
            error[j] -= l * error[i];
            for k in i + 1..6 {
                p[j][k] -= l * p[i][k];
            }
        }
    }
    [sum, attitude]
}

// For even degrees of freedom the chi-square upper tail is a finite
// Poisson sum. Accumulate log terms to avoid underflow at 1536 dof.
fn band(dim: usize, alpha: f64) -> [f64; 2] {
    [1. - alpha / 2., alpha / 2.].map(|tail| {
        let (mut lo, mut hi) = (0., 2. * dim as f64);
        for _ in 0..55 {
            let mid = (lo + hi) * 0.5;
            let x = mid * COUNT as f64 / 2.;
            let mut term = -x;
            let mut sum = term.exp();
            for i in 1..dim * COUNT / 2 {
                term += x.ln() - (i as f64).ln();
                sum += term.exp();
            }
            if sum > tail {
                lo = mid
            } else {
                hi = mid
            }
        }
        lo
    })
}
#[derive(Default, Clone)]
struct Epoch {
    sum: [f64; 3],
    updates: usize,
}
#[test]
#[ignore = "release consistency study"]
fn ensemble() {
    let mut epochs = vec![Epoch::default(); 3601];
    let mut angles = Vec::new();
    let mut rates = Vec::new();
    let mut biases = Vec::new();
    let mut bridged = Vec::new();
    let mut bounds = Vec::new();
    let mut misses = 0;
    let mut at_gap = 0;
    let mut first = None;
    let mut recovery = Vec::new();
    let mut conditioning: f64 = 0.;
    for seed in seeds() {
        let mut src = Source::new(seed);
        let mut f = Filter::default();
        let mut restart = None;
        for (k, e) in epochs.iter_mut().enumerate() {
            let r = Motion::Constant(0.001).at(k as u64 * T);
            let mut p = src.packet(
                k,
                r.attitude,
                r.rate_inertial_rad_s.vector(),
                r.rate_inertial_rad_s.vector(),
                1.,
            );
            let gap = matches!(k,200..=209|600..=659|1500..=1799);
            if gap {
                p.tracker = None;
            }
            let o = f.tick(p);
            let s = f.current();
            assert_ne!(o.event, Event::Numerical, "{seed:x} {k}");
            let [full, att] = nees(s, r.attitude, src.bias);
            e.sum[0] += full;
            e.sum[1] += att;
            if let Some(n) = o.nis {
                e.sum[2] += n;
                e.updates += 1;
            }
            let angle = score::pointing(s.q, r.attitude).1;
            if k == 300 {
                biases.push(norm(diff(src.bias, s.bias)));
            }
            if matches!(k, 660 | 1800) {
                restart = Some(k);
            }
            if o.message.valid {
                assert!(p.now - f.fused().unwrap() <= 12 * T && o.bound_udeg <= 15000);
                if let Some(j) = restart.take() {
                    recovery.push((k - j + 1) as f64);
                }
                if k >= 120 && !gap {
                    angles.push(angle);
                }
                rates.push(norm(diff(
                    r.rate_inertial_rad_s.vector(),
                    o.message.value.body_rate,
                )));
                let miss = angle * 1e6 > o.bound_udeg as f64;
                if miss {
                    misses += 1;
                    first.get_or_insert((seed, k));
                }
                if k == 209 {
                    bridged.push(angle);
                    at_gap += usize::from(miss);
                }
                bounds.push(o.bound_udeg as f64);
            }
            let diag: [f64; 6] = from_fn(|i| s.p[i][i]);
            conditioning = conditioning.max(
                diag.into_iter().fold(0., f64::max)
                    / diag.into_iter().fold(f64::INFINITY, f64::min),
            );
        }
    }
    let mut consistent = true;
    for (i, d) in [6, 3, 3].into_iter().enumerate() {
        let [lo, hi] = band(d, 0.01);
        let [l, h] = band(d, 0.05);
        let (mut count, mut inside) = (0, 0);
        print!("metric {i} band {lo:.6} {hi:.6}");
        for (k, e) in epochs.iter().enumerate() {
            if i == 2 && e.updates == 0 {
                continue;
            }
            let n = if i == 2 { e.updates } else { COUNT };
            let x = e.sum[i] / n as f64;
            count += 1;
            inside += usize::from((l..=h).contains(&x));
            if [150, 199, 209, 599, 611, 659, 1499, 1511, 1799, 3600].contains(&k) {
                print!(" {k}={x:.6}");
                consistent &= n == COUNT && (lo..=hi).contains(&x);
            }
        }
        println!(" 95% {inside}/{count}");
    }
    let a = ranks(&mut angles);
    let b = ranks(&mut biases);
    let g = ranks(&mut bridged);
    let r = ranks(&mut rates);
    println!("E2 {consistent} max diagonal ratio {conditioning} E3 {} angle {a:?} gap {g:?} n={} rate {r:?} bias {b:?}",a[1]<=0.005 && g[1]<=0.010 && r[1]<=40e-6 && b[1]<=3e-6,bridged.len());
    println!(
        "E4 misses {misses}/{} first {first:?} bound {:?} at gap {at_gap} {:?} E5 return {:?} n={}",
        bounds.len(),
        ranks(&mut bounds),
        stats::wilson(at_gap),
        ranks(&mut recovery),
        recovery.len()
    );
}
