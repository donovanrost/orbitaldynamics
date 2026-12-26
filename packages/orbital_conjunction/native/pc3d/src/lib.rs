mod integrate;
mod orbit;
mod rate;
#[allow(clippy::approx_constant)] // Preserve the tabulated quadrature coordinates.
mod rules;
mod usage;
use orbit::*;

#[derive(Default)]
struct Stats {
    adaptive: bool,
    work: rate::Work,
    setup_ns: u64,
    fallback_ns: u64,
    failed_ns: u64,
    steps: Vec<usize>,
    flux: Vec<f64>,
    iterations: usize,
    failures: usize,
    profile: bool,
    pop_ns: u64,
    sphere_ns: u64,
}

#[derive(Default, rustler::NifMap)]
#[rustler(encode)]
struct ResultMap {
    work: rate::Work,
    setup_ns: u64,
    fallback_ns: u64,
    failed_ns: u64,
    steps: Vec<usize>,
    reason: &'static str,
    nc: f64,
    segment_s: (f64, f64),
    duration_s: (f64, f64),
    t_peak_s: f64,
    evaluations: usize,
    refinements: usize,
    pop_iterations: usize,
    pop_failures: usize,
    peaks: usize,
    valleys: Vec<f64>,
    edge: bool,
    average_nodes: f64,
    reoriented: bool,
    profile_ns: (u64, u64),
}

#[derive(rustler::NifMap)]
#[rustler(decode)]
struct Options {
    adaptive: bool,
    profile: bool,
}

#[rustler::nif(schedule = "DirtyCpu")]
fn calculate(
    a: Vec<f64>,
    b: Vec<f64>,
    radius: f64,
    window: (f64, f64),
    explicit: bool,
    cap: usize,
    options: Options,
) -> ResultMap {
    let fail = |reason| ResultMap {
        reason,
        ..ResultMap::default()
    };
    if a.len() != 42 || b.len() != 42 || cap > 8192 {
        return fail("invalid_input");
    }
    let pair = match prepare(&a, &b) {
        Ok(pair) => pair,
        Err(reason) => return fail(reason),
    };
    let mut result = integrate::run(
        pair.orbits,
        radius,
        window,
        explicit,
        cap,
        options.adaptive,
        options.profile,
    )
    .unwrap_or_else(|| fail("numerical_range"));
    result.reoriented = pair.rotated;
    result
}

struct Pair {
    orbits: [Orbit; 2],
    relative: X,
    covariance: M,
    rotated: bool,
}

fn prepare(a: &[f64], b: &[f64]) -> Result<Pair, &'static str> {
    if a.len() != 42 || b.len() != 42 {
        return Err("invalid_input");
    }
    let mut x = X::from_row_slice(&a[..6]);
    let mut y = X::from_row_slice(&b[..6]);
    let mut c = P::from_row_slice(&a[6..]);
    let mut d = P::from_row_slice(&b[6..]);
    let mut rotated = false;
    for _ in 0..2 {
        if !retro(&x) && !retro(&y) {
            break;
        }
        rotated = true;
        let perm = P::from_fn(|i, j| {
            if j == 3 * (i / 3) + (i + 1) % 3 {
                1.
            } else {
                0.
            }
        });
        x = perm * x;
        y = perm * y;
        c = perm * c * perm.transpose();
        d = perm * d * perm.transpose();
    }
    let (Some(l), Some(m)) = (c.cholesky(), d.cholesky()) else {
        return Err("non_positive_definite");
    };
    let (Some(p), Some(q)) = (Orbit::new(x, l.l()), Orbit::new(y, m.l())) else {
        return Err("unsupported_orbit");
    };

    Ok(Pair {
        orbits: [p, q],
        relative: y - x,
        covariance: (c + d).fixed_view::<3, 3>(0, 0).into_owned(),
        rotated,
    })
}

#[rustler::nif(schedule = "DirtyCpu")]
fn usage(a: Vec<f64>, b: Vec<f64>, radius: f64) -> usage::Evidence {
    match prepare(&a, &b) {
        Ok(pair) => usage::run(pair, radius),
        Err(reason) => usage::Evidence {
            reason,
            ..Default::default()
        },
    }
}
rustler::init!("Elixir.Orbital.Conjunction.Pc3DNative");
