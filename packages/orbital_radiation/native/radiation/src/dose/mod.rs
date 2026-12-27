// SHIELDOSE-2, NISTIR 5477 Appendix B. Separate interpolation of the
// transport database from the much cheaper repeated spectral integration.
mod spline;
mod tables;

use rustler::{Error, NifResult, ResourceArc};
use spline::Curve;
use tables::{logs, Tables};

type Grid = (f64, f64, usize);
struct Mesh {
    x: Vec<f64>,
    step: f64,
    matrices: Vec<Matrix>,
}

struct Matrix {
    data: Vec<f64>,
    // Energies below the particle range have zero response. Keep the
    // dense row stride and skip full SIMD groups in that prefix.
    starts: Vec<usize>,
}
struct Response {
    depth_log: Vec<f64>,
    electron: Mesh,
    proton: Mesh,
}
#[rustler::resource_impl]
impl rustler::Resource for Response {}

fn ordered(v: &[f64]) -> bool {
    !v.is_empty()
        && v[0] > 0.
        && v.iter().all(|x| x.is_finite())
        && v.windows(2).all(|p| p[0] < p[1])
}

impl Mesh {
    fn new((lo, hi, n): Grid, build: impl FnOnce(&[f64]) -> Vec<Vec<f64>>) -> NifResult<Self> {
        if !(3..=4097).contains(&n) || !ordered(&[lo, hi]) {
            return Err(Error::BadArg);
        }
        let step = (hi / lo).ln() / (n - 1) as f64;
        let x: Vec<_> = (0..n).map(|i| lo.ln() + i as f64 * step).collect();
        let mut matrices = build(&x);
        // ln(E) Jacobian, Simpson interval, MeV/g to rad, and planar
        // current for omnidirectional isotropic incidence.
        let factors: Vec<_> = x
            .iter()
            .map(|t| t.exp() * step * 1.6021892e-8 / 12.)
            .collect();
        for row in matrices.iter_mut().flat_map(|m| m.chunks_exact_mut(n)) {
            for (v, f) in row.iter_mut().zip(&factors) {
                *v *= f;
                if !v.is_finite() {
                    return Err(Error::BadArg);
                }
            }
        }
        let matrices = matrices
            .into_iter()
            .map(|data| {
                let starts = data
                    .chunks_exact(n)
                    .map(|row| row.iter().position(|&v| v != 0.).unwrap_or(n) / 8 * 8)
                    .collect();
                Matrix { data, starts }
            })
            .collect();
        Ok(Self { x, step, matrices })
    }

    fn index(&self, x: f64) -> usize {
        (((x.ln() - self.x[0]) / self.step).round() as usize).min(self.x.len() - 1)
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn dose_prepare(
    data: ResourceArc<Tables>,
    det: usize,
    mode: usize,
    z: Vec<f64>,
    eg: Grid,
    pg: Grid,
) -> NifResult<ResourceArc<Response>> {
    if det >= 11
        || !(1..=3).contains(&mode)
        || !(3..=1000).contains(&z.len())
        || !ordered(&z)
        || z[z.len() - 1] > 50.
    {
        return Err(Error::BadArg);
    }
    let depth_log = logs(&z);
    if depth_log.windows(2).any(|w| w[0] >= w[1]) {
        return Err(Error::BadArg);
    }
    let electron = Mesh::new(eg, |x| data.electron(det, x, &z).into())?;
    let proton = Mesh::new(pg, |x| vec![data.proton(det, mode, x, &z)])?;
    Ok(ResourceArc::new(Response {
        depth_log,
        electron,
        proton,
    }))
}

// SD2 INTEG uses a symmetric six-point start for an even number of
// ordinates, followed by ordinary Simpson panels sharing the last point.
fn weight(i: usize, n: usize) -> f64 {
    match n {
        1 => 0.,
        2 => 1.5,
        4 => [1.125, 3.375, 3.375, 1.125][i],
        _ if n % 2 == 0 && i < 5 => [1., 3.875, 2.625, 2.625, 3.875][i],
        _ if i == 0 || i + 1 == n => 1.,
        _ if (n - i) % 2 == 0 => 4.,
        _ => 2.,
    }
}

fn dot(a: &[f64], b: &[f64]) -> f64 {
    let mut lanes = [0.; 8];
    let n = a.len() / 8 * 8;
    for (x, y) in a[..n].chunks_exact(8).zip(b[..n].chunks_exact(8)) {
        for i in 0..8 {
            lanes[i] += x[i] * y[i];
        }
    }
    lanes.iter().sum::<f64>() + a[n..].iter().zip(&b[n..]).map(|(x, y)| x * y).sum::<f64>()
}

// Appendix C DOSCON doubles Appendix B's hemisphere result at the centre.
fn sphere(z: &[f64], d: &[f64]) -> (Vec<f64>, usize) {
    let n = d.iter().take_while(|&&v| v > 0.).count();
    let mut result = vec![0.; z.len()];
    if n == 1 {
        result[0] = 2. * d[0];
    }
    if n >= 2 {
        let slopes = Curve::new(&z[..n], logs(&d[..n])).slopes();
        for (i, s) in slopes.into_iter().enumerate() {
            result[i] = 2. * d[i] * (1. - s);
        }
    }
    (result, n)
}

type Fold = (Vec<Vec<f64>>, Vec<usize>, Vec<(f64, f64)>);
#[rustler::nif(schedule = "DirtyCpu")]
fn dose_fold(
    response: ResourceArc<Response>,
    electron: bool,
    energy: Vec<f64>,
    fluence: Vec<f64>,
) -> NifResult<Fold> {
    if energy.len() != fluence.len()
        || !ordered(&energy)
        || fluence.iter().any(|&v| v < 0. || !v.is_finite())
    {
        return Err(Error::BadArg);
    }
    let mesh = if electron {
        &response.electron
    } else {
        &response.proton
    };
    let mut weights = vec![0.; mesh.x.len()];
    let mut windows = vec![];
    let mut stop = 0;
    // Zero gaps separate independent log splines. Edge intervals touching
    // a zero have no contribution. The caller reports their trapezoid area.
    let mut start = 0;
    while start < fluence.len() {
        if fluence[start] == 0. {
            start += 1;
            continue;
        }
        let mut end = start + 1;
        while end < fluence.len() && fluence[end] > 0. {
            end += 1
        }
        if end - start < 2 {
            return Err(Error::BadArg);
        }
        if energy[end - 1].ln() < mesh.x[0] || energy[start].ln() > mesh.x[mesh.x.len() - 1] {
            start = end;
            continue;
        }
        let first = mesh.index(energy[start]);
        let last = mesh.index(energy[end - 1]);
        if first == last {
            return Err(Error::BadArg);
        }
        let curve = Curve::new(&logs(&energy[start..end]), logs(&fluence[start..end]));
        for (i, value) in curve.on_grid(&mesh.x[first..=last]).enumerate() {
            weights[first + i] += weight(i, last - first + 1) * value.exp();
        }
        stop = last + 1;
        windows.push((mesh.x[first].exp(), mesh.x[last].exp()));
        start = end;
    }
    let mut curves = vec![];
    let mut counts = vec![];
    for (i, matrix) in mesh.matrices.iter().enumerate() {
        let d: Vec<_> = matrix
            .data
            .chunks_exact(weights.len())
            .zip(&matrix.starts)
            .map(|(r, &start)| {
                if start < stop {
                    dot(&r[start..stop], &weights[start..stop])
                } else {
                    0.
                }
            })
            .collect();
        if i % 2 == 0 {
            let (s, n) = sphere(&response.depth_log, &d);
            counts.push(n);
            curves.push(s);
        }
        curves.push(d);
    }
    if curves.iter().flatten().any(|v| !v.is_finite()) {
        return Err(Error::BadArg);
    }
    Ok((curves, counts, windows))
}
