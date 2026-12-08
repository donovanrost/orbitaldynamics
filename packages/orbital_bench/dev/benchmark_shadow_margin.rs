use std::{env, fs, hint::black_box, time::Instant};
#[inline(never)]
fn shadow(x: &[f64], y: &[f64], z: &[f64], sx: &[f64], sy: &[f64], sz: &[f64], out: &mut [f64]) {
    let n = out.len();
    assert!([x, y, z, sx, sy, sz].iter().all(|c| c.len() == n));
    for i in 0..n {
        let a = x[i] * sx[i] + y[i] * sy[i] + z[i] * sz[i];
        let dx = x[i] - a * sx[i];
        let dy = y[i] - a * sy[i];
        let dz = z[i] - a * sz[i];
        out[i] = a.max((dx * dx + dy * dy + dz * dz).sqrt() - 6378.137);
    }
}
fn main() {
    let file = env::args().nth(1).unwrap();
    let bytes = fs::read(&file).unwrap();
    let vals: Vec<_> = bytes
        .chunks_exact(8)
        .map(|b| f64::from_ne_bytes(b.try_into().unwrap()))
        .collect();
    let n = vals.len() / 6;
    let c: Vec<_> = vals.chunks(n).collect();
    let mut out = vec![0.; n];
    let mut times = Vec::new();
    for _ in 0..21 {
        let t = Instant::now();
        for _ in 0..1000 {
            shadow(c[0], c[1], c[2], c[3], c[4], c[5], black_box(&mut out));
            black_box(&out);
        }
        times.push(t.elapsed().as_nanos() / 1000);
    }
    times.sort();
    println!("{} rows: {} ns", n, times[10]);
    let reference = fs::read(file + ".reference").unwrap();
    assert_eq!(reference.len(), 8 * n);
    for (actual, bytes) in out.iter().zip(reference.chunks_exact(8)) {
        let expected = f64::from_ne_bytes(bytes.try_into().unwrap());
        assert!((actual - expected).abs() < 1.0e-8 && (*actual >= 0.) == (expected >= 0.));
    }
}
