// Brute-force the visible surface in concentric circles of apparent radius.
// At each radius the closest illuminated azimuth is the look azimuth or a
// terminator endpoint. Evaluate both choices in observer coordinates.
use std::io::Read;
const N: usize = 8641;
fn read(file: &mut impl Read, n: usize) -> Vec<f64> {
    let mut buf = vec![0; 8 * n];
    file.read_exact(&mut buf).unwrap();
    buf.chunks_exact(8)
        .map(|v| f64::from_ne_bytes(v.try_into().unwrap()))
        .collect()
}
fn dot(a: &[f64], b: &[f64]) -> f64 {
    (0..3).map(|i| a[i] * b[i]).sum()
}
fn main() {
    let mut file = std::fs::File::open(std::env::args().nth(1).unwrap()).unwrap();
    let env = read(&mut file, 9 * N);
    let mut reached = 0;
    let mut products = 0;
    let mut excess = 0_f64;
    let mut residual = 0_f64;
    let mut worst = 0_f64;
    let mut changed = 0;
    let mut count = 0;
    let earth = 6378.137_f64;
    let r = 7000_f64;
    let horizon = (earth / r).asin();
    let circles: Vec<_> = (0..=512)
        .map(|i| {
            let (s, c) = (horizon * i as f64 / 512.).sin_cos();
            let dist = r * c - (earth * earth - r * r * s * s).max(0.).sqrt();
            (s, c, r - dist * c, dist * s)
        })
        .collect();
    for _ in 0..200 {
        let a = read(&mut file, 7 * N);
        let b = read(&mut file, 7 * N);
        let left = read(&mut file, N);
        let right = read(&mut file, N);
        let sa = read(&mut file, N);
        let sb = read(&mut file, N);
        let clearance = read(&mut file, N);
        for j in 0..N {
            if clearance[j] < 0. {
                continue;
            }
            let sun = &env[9 * j + 3..];
            let a = &a[7 * j + 1..];
            let b = &b[7 * j + 1..];
            for (p, q, arc, exact) in [(a, b, left[j], sa[j]), (b, a, right[j], sb[j])] {
                if arc < 0. {
                    continue;
                }
                let d = [q[0] - p[0], q[1] - p[1], q[2] - p[2]];
                let length = dot(&d, &d).sqrt();
                let z = dot(p, sun) / r;
                let m = (dot(sun, sun) - z * z).max(0.).sqrt();
                let nadir = -dot(p, &d) / (r * length);
                let h = (1. - nadir * nadir).max(0.).sqrt();
                let x = (dot(sun, &d) / length + nadir * z) / m;
                let y = (h * h - x * x).max(0.).sqrt();
                let disk = nadir.acos() - horizon;
                if disk < 0.
                    || (x * earth * (1. - (earth / r).powi(2)).sqrt() * m
                        < h * (earth * earth - earth * earth * z / r))
                {
                    products += 1;
                    if disk < 0.04 && clearance[j] >= 80. && length <= 6500. {
                        reached += 1
                    }
                }
                let mut best = arc.cos();
                for &(s, c, axial, side) in &circles {
                    let limit = earth * earth - axial * z;
                    let rad = side * m;
                    if limit > rad {
                        continue;
                    }
                    let proj = if x * rad >= h * limit {
                        h
                    } else {
                        let u = limit / rad;
                        x * u + y * (1. - u * u).max(0.).sqrt()
                    };
                    best = best.max(c * nadir + s * proj)
                }
                let surface = best.min(1.).acos().to_degrees();
                let arc = arc.to_degrees();
                count += 1;
                residual = residual.max(surface - exact.to_degrees());
                excess = excess.max(exact.to_degrees() - surface);
                if surface <= 30. {
                    worst = worst.max(arc - surface);
                    if arc > 30. {
                        changed += 1
                    }
                }
            }
        }
    }
    println!("sweep minus computed max {residual}, reverse {excess} deg, {products} product search candidates, {reached} window search candidates");
    println!("{count} visible views with illuminated limb, maximum excess {worst} deg where surface within 30 deg, {changed} decisions differ at 30 deg");
}
