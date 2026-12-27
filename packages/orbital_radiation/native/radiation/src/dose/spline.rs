// Natural cubic spline. Eliminate the tridiagonal system for the quadratic
// coefficients, then recover the endpoint slopes (also used for spheres).
pub(super) struct Curve {
    x: Vec<f64>,
    y: Vec<f64>,
    slope: Vec<f64>,
    quad: Vec<f64>,
}

impl Curve {
    pub fn new(x: &[f64], y: Vec<f64>) -> Self {
        let n = x.len();
        let mut quad = vec![0.; n];
        let mut slope = vec![0.; n];
        for i in 1..n - 1 {
            let a = x[i] - x[i - 1];
            let b = x[i + 1] - x[i];
            let d = 2. * (a + b) - a * slope[i - 1];
            slope[i] = b / d;
            quad[i] = (3. * ((y[i + 1] - y[i]) / b - (y[i] - y[i - 1]) / a) - a * quad[i - 1]) / d;
        }
        for i in (0..n - 1).rev() {
            quad[i] -= slope[i] * quad[i + 1];
            let h = x[i + 1] - x[i];
            slope[i] = (y[i + 1] - y[i]) / h - h * (2. * quad[i] + quad[i + 1]) / 3.;
        }
        slope[n - 1] = slope[n - 2] + (x[n - 1] - x[n - 2]) * quad[n - 2];
        Self {
            x: x.to_vec(),
            y,
            slope,
            quad,
        }
    }
    pub fn slopes(self) -> Vec<f64> {
        self.slope
    }
    pub fn at(&self, x: f64) -> f64 {
        self.evaluate(interval(&self.x, x), x)
    }

    // Both meshes are increasing, so locate every spectral interval in
    // one sweep rather than performing a binary search at each energy.
    pub fn on_grid<'a>(&'a self, xs: &'a [f64]) -> impl Iterator<Item = f64> + 'a {
        let mut i = 0;
        xs.iter().map(move |&x| {
            while i + 2 < self.x.len() && self.x[i + 1] < x {
                i += 1;
            }
            self.evaluate(i, x)
        })
    }

    fn evaluate(&self, i: usize, x: f64) -> f64 {
        let h = x - self.x[i];
        let cubic = (self.quad[i + 1] - self.quad[i]) / (3. * (self.x[i + 1] - self.x[i]));
        self.y[i] + h * (self.slope[i] + h * (self.quad[i] + h * cubic))
    }
}

fn interval(xs: &[f64], x: f64) -> usize {
    xs.partition_point(|&v| v < x).clamp(1, xs.len() - 1) - 1
}

pub(super) fn linear(xs: &[f64], ys: &[f64], x: f64) -> f64 {
    let i = interval(xs, x);
    ys[i] + (x - xs[i]) / (xs[i + 1] - xs[i]) * (ys[i + 1] - ys[i])
}
