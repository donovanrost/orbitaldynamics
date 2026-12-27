use rustler::{Error, NifResult};

pub type Table = Vec<(f64, f64)>;

// Mean background is capped at 32 counts/slot. Beyond 160 counts its
// Poisson tail is below 1e-57, including the maximum number of slots.
const N: usize = 161;
fn error_weights(background: f64, m: usize) -> [f64; N] {
    let mut mass = [0.; N];
    mass[0] = (-background).exp();
    for k in 1..N {
        mass[k] = mass[k - 1] * background / k as f64;
    }
    let mut above = 0.;
    let mut weights = [0.; N];
    for k in (0..N).rev() {
        // Condition on the pulse slot containing k. Given no larger
        // noise slot, average 1/(1 + ties) over the binomial tie count.
        let p = mass[k];
        let n = m as f64;
        weights[k] = if above >= 1. {
            1.
        } else {
            let t = (p / (1. - above)).min(1.);
            let tie_loss = if t * n < 1e-5 {
                (n - 1.) * t * (0.5 - (n - 2.) * t / 6.)
            } else {
                1. + (n * (-t).ln_1p()).exp_m1() / (n * t)
            };
            let larger = -((n - 1.) * (-above).ln_1p()).exp_m1();
            larger + (1. - larger) * tie_loss
        };
        above += p;
    }
    weights
}

fn required(background: f64, m: usize, ber: f64) -> f64 {
    if background == 0. {
        return -(2. * ber).ln();
    }
    let weights = error_weights(background, m.max(2));
    let error = |signal: f64| {
        let on = background + signal;
        let mut mass = (-on).exp();
        let mut error = 0.;
        if m == 1 {
            // Equal priors: summing the smaller likelihood in each bin
            // implements the optimal integer threshold, including ties.
            let mut off = (-background).exp();
            for k in 1..=N {
                error += mass.min(off);
                mass *= on / k as f64;
                off *= background / k as f64;
            }
            error / 2.
        } else {
            for (k, w) in weights.iter().enumerate() {
                error += mass * w;
                mass *= on / (k + 1) as f64;
            }
            error * m as f64 / (2. * (m - 1) as f64)
        }
    };
    let (mut l, mut h) = (0., 512.);
    for _ in 0..45 {
        let x = (l + h) / 2.;
        if error(x) > ber {
            l = x
        } else {
            h = x
        }
    }
    h
}

pub fn interpolate(table: &Table, b: f64) -> f64 {
    if table.len() == 1 || b <= table[0].0 {
        return table[0].1;
    }
    let i = table.partition_point(|v| v.0 < b).min(table.len() - 1);
    let (x, y) = table[i - 1];
    let (u, v) = table[i];
    y + (v - y) * ((b - x) / (u - x)).min(1.)
}

// Refine in watts, including the origin. Check both sides of threshold
// changes in photon-counting OOK, where the slope can jump.
fn refine(f: &impl Fn(f64) -> f64, t: &mut Table, end: (f64, f64), depth: u32) -> NifResult<()> {
    let (x, y) = *t.last().unwrap();
    let (u, v) = end;
    let mid = (x + u) / 2.;
    for z in [0.5, 0.25, 0.75] {
        let b = x + (u - x) * z;
        if ((y + (v - y) * z) / f(b) - 1.).abs() > 0.0008 {
            if depth == 0 || t.len() > 8192 {
                return Err(Error::BadArg);
            }
            refine(f, t, (mid, f(mid)), depth - 1)?;
            return refine(f, t, end, depth - 1);
        }
    }
    t.push(end);
    Ok(())
}

#[rustler::nif(schedule = "DirtyCpu")]
fn counting(m: usize, ber: f64, dark: f64, maximum: f64) -> NifResult<Table> {
    if !(1..=1024).contains(&m)
        || !(1e-12..=0.1).contains(&ber)
        || dark < 0.
        || maximum < 0.
        || dark + maximum > 32.
    {
        return Err(Error::BadArg);
    }
    let solve = |b| required(b + dark, m, ber);
    let mut table = vec![(0., solve(0.))];
    if maximum > 0. {
        refine(&solve, &mut table, (maximum, solve(maximum)), 64)?
    }
    Ok(table)
}
