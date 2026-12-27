// Seltzer, NISTIR 5477 Appendix B, pp. B-2 to B-7. Keep each tabulation
// in its native scaled depth variable. Only the response matrices use
// physical areal density throughout.
use super::spline::{linear, Curve};
use rustler::{Binary, Error, NifResult, ResourceArc};

pub struct Tables {
    p: Vec<f64>,
    e: Vec<f64>,
}
#[rustler::resource_impl]
impl rustler::Resource for Tables {}

fn parse(bytes: &[u8], dims: &[usize], size: usize) -> NifResult<Vec<f64>> {
    if bytes.len() > 1_000_000 {
        return Err(Error::BadArg);
    }
    let mut lines = std::str::from_utf8(bytes)
        .map_err(|_| Error::BadArg)?
        .lines();
    lines.next();
    let shape = lines
        .next()
        .ok_or(Error::BadArg)?
        .split_whitespace()
        .map(str::parse)
        .collect::<Result<Vec<usize>, _>>()
        .map_err(|_| Error::BadArg)?;
    let data = lines
        .flat_map(str::split_whitespace)
        .map(str::parse)
        .collect::<Result<Vec<f64>, _>>()
        .map_err(|_| Error::BadArg)?;
    if shape != dims || data.len() != size || !data.iter().all(|v| v.is_finite()) {
        return Err(Error::BadArg);
    }
    Ok(data)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn dose_tables(p: Binary, e: Binary) -> NifResult<ResourceArc<Tables>> {
    Ok(ResourceArc::new(Tables {
        p: parse(&p, &[133, 28, 49, 51, 11], 32909)?,
        e: parse(&e, &[81, 14, 33, 51, 37, 47, 11], 31617)?,
    }))
}

pub(super) fn logs(xs: &[f64]) -> Vec<f64> {
    xs.iter().map(|v| v.ln()).collect()
}
fn take<'a>(data: &mut &'a [f64], n: usize) -> &'a [f64] {
    let (v, rest) = data.split_at(n);
    *data = rest;
    v
}
fn columns(rows: &[Vec<f64>], axis: &[f64]) -> Vec<Curve> {
    (0..rows[0].len())
        .map(|i| Curve::new(axis, rows.iter().map(|r| r[i]).collect()))
        .collect()
}

impl Tables {
    pub fn proton(&self, det: usize, mode: usize, grid: &[f64], z: &[f64]) -> Vec<f64> {
        let mut p = self.p.as_slice();
        let range = Curve::new(&logs(take(&mut p, 133)), logs(take(&mut p, 133)));
        let neutron_axis = logs(take(&mut p, 28));
        let neutron = Curve::new(&neutron_axis, take(&mut p, 28).to_vec());
        let energies = logs(take(&mut p, 49));
        let depth = take(&mut p, 51);
        let mut dose = vec![];
        let mut ratios = vec![];
        for row in p.chunks_exact(13 * 51) {
            let start = usize::from(mode != 1) * 51;
            let mut d = row[start..start + 51].to_vec();
            // B-2 fills the zero sentinel by continuing the last log slope.
            // The oracle stores this endpoint rounded to four digits.
            d[50] = d[49] * d[49] / d[48];
            dose.push(logs(&d));
            ratios.push(row[(2 + det) * 51..(3 + det) * 51].to_vec());
        }
        let dose = columns(&dose, &energies);
        let ratios = columns(&ratios, &energies);
        let mut out = vec![0.; grid.len() * z.len()];
        for (i, &x) in grid.iter().enumerate() {
            let energy = x.exp();
            let r = range.at(x).exp();
            let t = x.clamp(energies[0], energies[48]);
            let curve = Curve::new(
                depth,
                dose.iter()
                    .zip(&ratios)
                    .map(|(d, a)| d.at(t) + a.at(t).ln())
                    .collect(),
            );
            let tail = if mode == 3 && x > neutron_axis[0] {
                0.03 * energy * neutron.at(x)
            } else {
                0.
            };
            for (row, &depth_g) in out.chunks_exact_mut(grid.len()).zip(z) {
                let u = depth_g / r;
                let primary = if u < depth[50] {
                    energy / r * curve.at(u).exp()
                } else {
                    0.
                };
                row[i] = primary + tail * (-0.03 * depth_g).exp();
            }
        }
        out
    }

    pub fn electron(&self, det: usize, grid: &[f64], z: &[f64]) -> [Vec<f64>; 4] {
        let mut e = self.e.as_slice();
        let axis = logs(take(&mut e, 81));
        let range = Curve::new(&axis, logs(take(&mut e, 81)));
        let yield_curve = Curve::new(&axis, logs(take(&mut e, 81)));
        let energies = logs(take(&mut e, 14));
        let absorption = Curve::new(&energies, logs(take(&mut e, 14)));
        let scale = Curve::new(&energies, logs(take(&mut e, 14)));
        let mut bs = take(&mut e, 33).to_vec();
        bs.push(2.);
        let ze = take(&mut e, 51);
        let zs = logs(take(&mut e, 37));
        let zb = logs(take(&mut e, 47));
        let mut rows = vec![];
        for block in e.chunks_exact(70 + 22 * 98) {
            let mut row = logs(&block[..33]);
            row.push(1e-7_f64.ln());
            row.extend(logs(&block[33..70]));
            let ratios = &block[70 + det * 196..];
            // IRBEM data history: “Corrected reversed Bremmstrahlung tables
            // for IDET>1” (June 2013). Al's semi-infinite ratios are unity
            // for both channels. For the other detectors the finite slab
            // loses backscatter in the opposite file slot for photons.
            for m in 0..2 {
                let b = if det == 0 { m } else { 1 - m };
                row.extend_from_slice(&ratios[m * 98..m * 98 + 51]);
                row.extend_from_slice(&ratios[b * 98 + 51..b * 98 + 98]);
            }
            rows.push(row);
        }
        let mut out = std::array::from_fn(|_| vec![0.; grid.len() * z.len()]);
        let mut values = [0.; 267];
        for (i, &x) in grid.iter().enumerate() {
            let energy = x.exp();
            let r = range.at(x).exp();
            let rs = r * scale.at(x).exp();
            let ef = energy * absorption.at(x).exp() / rs;
            let bf = energy * yield_curve.at(x).exp() / r;
            let t = x.clamp(energies[0], energies[13]);
            let k = energies.partition_point(|&v| v < t).max(1);
            let a = (t - energies[k - 1]) / (energies[k] - energies[k - 1]);
            for ((v, &lo), &hi) in values.iter_mut().zip(&rows[k - 1]).zip(&rows[k]) {
                *v = lo + a * (hi - lo);
            }
            // B-6 uses linear interpolation in energy but cubic in
            // scaled depth for electrons. Both axes are linear for photons.
            let base = Curve::new(&bs, values[..34].to_vec());
            let factor = [71, 169].map(|i| Curve::new(ze, values[i..i + 51].to_vec()));
            for (j, &d) in z.iter().enumerate() {
                let u = d / rs;
                let ed = if u < 2. { ef * base.at(u).exp() } else { 0. };
                let bd = bf * linear(&zs, &values[34..71], (d / r).ln()).exp();
                for m in 0..2 {
                    let ratio = &values[71 + m * 98..];
                    let er = factor[m].at((d / r).min(ze[50])).max(0.);
                    let br = linear(&zb, &ratio[51..], d.ln().min(zb[46])).max(0.);
                    out[m][j * grid.len() + i] = ed * er;
                    out[2 + m][j * grid.len() + i] = bd * br;
                }
            }
        }
        out
    }
}
