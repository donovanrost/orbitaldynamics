// Internal harmonics in geocentric Earth radii. Store coefficients in the
// monic associated Legendre basis so normalization is paid only once.
pub type Point = [f64; 3];
pub fn dot(a: Point, b: Point) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
pub fn norm(a: Point) -> f64 {
    dot(a, a).sqrt()
}
#[derive(PartialEq)]
pub struct Field {
    coeff: [[(f64, f64, f64); 11]; 11],
    degree: usize,
    pub moment: f64,
    pub axis: Point,
}
impl Field {
    pub fn parse(data: &str, gsfc: bool) -> Option<Self> {
        let mut coeff = [[(0., 0., 0.); 11]; 11];
        let mut lines = data.lines().skip(if gsfc { 4 } else { 1 });
        let degree = if gsfc { 10 } else { 6 };
        let mut zonal = 1.;
        for n in 1..=degree {
            let k = n as f64;
            zonal *= (2. * k - 1.) / k;
            let mut scale = zonal;
            for (m, row_coeff) in coeff.iter_mut().enumerate().take(n + 1) {
                let line = lines.next()?;
                let mut row = if gsfc { line.get(..72)? } else { line }.split_whitespace();
                if row.next()?.parse::<usize>().ok()? != n + 1
                    || row.next()?.parse::<usize>().ok()? != m + 1
                {
                    return None;
                }
                let mut num = || {
                    row.next()?
                        .parse::<f64>()
                        .ok()
                        .filter(|v| v.is_finite() && v.abs() < 1e6)
                };
                let mut g = num()?;
                let mut h = if gsfc || m > 0 { num()? } else { 0. };
                let j = m as f64;
                if gsfc {
                    if m > 0 {
                        scale *= ((k - j + 1.) * if m == 1 { 2. } else { 1. } / (k + j)).sqrt();
                    }
                    g += 10. * num()?;
                    h += 10. * num()?;
                    g += 100. * num()?;
                    h += 100. * num()?;
                    g *= -scale;
                    h *= -scale;
                }
                let recur = if n > m + 1 {
                    ((k - 1.).powi(2) - j * j) / ((2. * k - 1.) * (2. * k - 3.))
                } else {
                    0.
                };
                row_coeff[n] = (g, h, recur);
            }
        }
        let dip = [coeff[1][1].0, coeff[1][1].1, coeff[0][1].0];
        let moment = norm(dip);
        (moment > 0.).then(|| Self {
            coeff,
            degree,
            moment,
            axis: dip.map(|x| x / moment),
        })
    }
    pub fn at(&self, p: Point) -> Point {
        let [x, y, z] = p;
        let r = norm(p);
        let rho = (x * x + y * y).sqrt();
        let (c, s) = if rho > 0. {
            (x / rho, y / rho)
        } else {
            (1., 0.)
        };
        // IRBEM evaluates the angular part at WGS84 geodetic latitude
        // while retaining geocentric radius for radial attenuation.
        let mut u = z / r;
        let mut v = rho / r;
        const E2: f64 = 0.00669437999014;
        for _ in 0..4 {
            let height = z + E2 * (6378.137 / 6371.2) * u / (1. - E2 * u * u).sqrt();
            let d = (height * height + rho * rho).sqrt();
            u = height / d;
            v = rho / d;
        }
        v = v.max(1e-14);
        let (mut radial, mut north, mut east) = (0., 0., 0.);
        let (mut cm, mut sm) = (1., 0.);
        let inv = 1. / r;
        let mut diagonal = inv * inv;
        for m in 0..=self.degree {
            let mut q = diagonal;
            let mut dq = m as f64 * u * q / v;
            let (mut prev, mut dprev) = (0., 0.);
            for (n, &(g, h, a)) in self.coeff[m]
                .iter()
                .enumerate()
                .take(self.degree + 1)
                .skip(m)
            {
                if n > m {
                    (prev, q, dprev, dq) = (
                        q,
                        inv * (u * q - a * inv * prev),
                        dq,
                        inv * (u * dq - v * q - a * inv * dprev),
                    );
                }
                let amp = g * cm + h * sm;
                radial -= (n + 1) as f64 * amp * q;
                north -= amp * dq;
                east += m as f64 * (h * cm - g * sm) * q;
            }
            diagonal *= v * inv;
            (cm, sm) = (cm * c - sm * s, sm * c + cm * s);
        }
        east /= v;
        let horiz = radial * v - north * u;
        [
            horiz * c - east * s,
            horiz * s + east * c,
            radial * u + north * v,
        ]
    }
}

fn add(p: Point, v: Point, h: f64) -> Point {
    std::array::from_fn(|i| p[i] + v[i] * h)
}
pub fn hilton(i: f64, b: f64, m: f64) -> f64 {
    let a = (m / b).cbrt();
    let x = i / a;
    a * (1. + x * (1.35047 + x * (0.465376 + 0.0475455 * x))).cbrt()
}
#[derive(Clone, Copy)]
struct Node {
    p: Point,
    direction: Point,
    b: f64,
}
impl Field {
    fn node(&self, p: Point) -> Node {
        let field = self.at(p);
        let b = norm(field);
        Node {
            p,
            direction: field.map(|x| x / b),
            b,
        }
    }
    fn advance(&self, start: Node, h: f64) -> Node {
        let Node {
            p, direction: a, ..
        } = start;
        let b = self.node(add(p, a, h / 2.)).direction;
        let c = self.node(add(p, b, h / 2.)).direction;
        let d = self.node(add(p, c, h)).direction;
        let sum = std::array::from_fn(|i| a[i] + 2. * (b[i] + c[i]) + d[i]);
        self.node(add(p, sum, h / 6.))
    }
    // McIlwain invariant between conjugate mirror points. The step is
    // measured along the field in units of the local dipole shell radius.
    pub fn trace(&self, p: Point, vector: Point) -> Option<(f64, f64)> {
        let steps = 50;
        let r = norm(p);
        if !(0.95..=16.).contains(&r) {
            return None;
        }
        let shell = r / (1. - (dot(p, self.axis) / r).powi(2));
        if !(0.0..=100.).contains(&shell) {
            return None;
        }
        let h = shell / steps as f64;
        let b = norm(vector);
        let start = Node {
            p,
            b,
            direction: vector.map(|x| x / b),
        };
        let left = self.advance(start, -h);
        let right = self.advance(start, h);
        let (mut cur, h) = if left.b < right.b {
            (left, -h)
        } else {
            (right, h)
        };
        if cur.b >= b {
            let min = vertex(left.b, b, right.b);
            return (min > 0.).then(|| (min, (self.moment / min).cbrt()));
        }
        let mut sum = 0.;
        let mut prev = b;
        let mut min = b;
        for _ in 1..=20 * steps {
            let next = self.advance(cur, h);
            if cur.b <= prev && cur.b <= next.b {
                min = min.min(vertex(prev, cur.b, next.b));
            }
            let y = (1. - cur.b / b).sqrt();
            sum += y;
            if next.b >= b {
                // Finish the trapezoid at the linearly located conjugate mirror.
                let fraction = (b - cur.b) / (next.b - cur.b);
                let i = h.abs() * (sum - 0.5 * y * (1. - fraction));
                let l = hilton(i, b, self.moment);
                return (l.is_finite() && min > 0.).then_some((min, l));
            }
            if !(0.5..=100.).contains(&norm(next.p)) {
                return None;
            }
            prev = cur.b;
            cur = next;
        }
        None
    }
}
fn vertex(a: f64, b: f64, c: f64) -> f64 {
    let curvature = a + c - 2. * b;
    if curvature > 0. {
        b - (c - a).powi(2) / (8. * curvature)
    } else {
        b
    }
}
