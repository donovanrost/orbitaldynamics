use rustfft::{num_complex::Complex64, Fft, FftPlanner};
use std::{
    f64::consts::{PI, TAU},
    sync::Arc,
};

pub type C = Complex64;
pub fn cis(x: f64) -> C {
    C::from_polar(1., x)
}

pub struct Grid {
    pub n: usize,
    pub dx: f64,
    pub x: Vec<f64>,
    pub f: Vec<f64>,
    fft: [Arc<dyn Fft<f64>>; 2],
    scratch: Vec<C>,
}
impl Grid {
    pub fn new(n: usize, dx: f64) -> Self {
        assert!(n >= 8 && n.is_multiple_of(2) && dx > 0.);
        let mut plan = FftPlanner::new();
        let fft = [plan.plan_fft_forward(n), plan.plan_fft_inverse(n)];
        let size = fft
            .iter()
            .map(|p| p.get_inplace_scratch_len())
            .max()
            .unwrap();
        let x = (0..n)
            .map(|i| (i as f64 - n as f64 / 2.) * dx)
            .collect::<Vec<_>>();
        let f = (0..n)
            .map(|i| x[(i + n / 2) % n] / (n as f64 * dx * dx))
            .collect();
        Self {
            n,
            dx,
            x,
            f,
            fft,
            scratch: vec![C::ZERO; size],
        }
    }
    // Both transforms unnormalised. Tile the transpose to keep columns local.
    pub fn transform(&mut self, a: &mut [C], inverse: bool) {
        let n = self.n;
        for _ in 0..2 {
            self.fft[inverse as usize].process_with_scratch(a, &mut self.scratch);
            for y in (0..n).step_by(16) {
                for x in (0..=y).step_by(16) {
                    for i in y..(y + 16).min(n) {
                        for j in x..(x + 16).min(i) {
                            a.swap(i * n + j, j * n + i);
                        }
                    }
                }
            }
        }
    }
    pub fn propagate(&mut self, a: &mut [C], lz: f64) {
        let h: Vec<_> = self
            .f
            .iter()
            .map(|f| cis(-PI * lz * f * f) / self.n as f64)
            .collect();
        self.transform(a, false);
        for (row, &y) in a.chunks_exact_mut(self.n).zip(&h) {
            for (v, &x) in row.iter_mut().zip(&h) {
                *v *= x * y;
            }
        }
        self.transform(a, true);
    }
    // Imaginary part of U* grad U, in rad/m times intensity.
    pub fn current(&mut self, a: &[C]) -> Vec<[f64; 2]> {
        let mut spectrum = a.to_vec();
        self.transform(&mut spectrum, false);
        let mut out = vec![[0.; 2]; a.len()];
        for axis in 0..2 {
            let mut b = spectrum.clone();
            for (i, v) in b.iter_mut().enumerate() {
                let k = if axis == 0 { i % self.n } else { i / self.n };
                *v *= C::new(0., TAU * self.f[k] / a.len() as f64);
            }
            self.transform(&mut b, true);
            for ((r, u), du) in out.iter_mut().zip(a).zip(b) {
                r[axis] = (u.conj() * du).im;
            }
        }
        out
    }
    pub fn chirp(&self, lz: f64) -> Vec<C> {
        let c: Vec<_> = self.x.iter().map(|x| cis(PI * x * x / lz)).collect();
        c.iter()
            .flat_map(|y| c.iter().map(move |x| x * y))
            .collect()
    }
}
