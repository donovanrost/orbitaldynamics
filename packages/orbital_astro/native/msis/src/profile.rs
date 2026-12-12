pub fn geo(height: f64, base: f64, radius: f64) -> f64 {
    (height - base) * (radius + base) / (radius + height)
}

#[derive(Clone, Copy, Default)]
struct Piece {
    x: f64,
    h: f64,
    y: f64,
    a: f64,
    b: f64,
    c: f64,
}

#[derive(Clone, Copy)]
pub struct Profile {
    top: f64,
    radius: f64,
    span: f64,
    temperature: f64,
    pieces: [Piece; 4],
    count: usize,
}

impl Profile {
    pub fn new(nodes: &[(f64, f64)], top_gradient: f64, bottom_gradient: f64, radius: f64) -> Self {
        let (top, temperature) = nodes[0];
        let (bottom, last) = nodes[nodes.len() - 1];
        let span = geo(bottom, top, radius);
        let ratio = (radius + bottom) / (radius + top);
        let mut slopes = [0.0; 5];
        let mut reduced = [(0.0, 0.0); 4];
        reduced[0] = (0.0, -top_gradient * span / (temperature * temperature));
        let count = nodes.len() - 1;
        slopes[count] = -bottom_gradient * span * ratio * ratio / (last * last);
        let mut pieces = [Piece::default(); 4];
        let mut secants = [0.0; 4];
        for (i, pair) in nodes.windows(2).enumerate() {
            let (height, temp) = pair[0];
            let x = geo(height, top, radius) / span;
            let h = geo(pair[1].0, top, radius) / span - x;
            let y = 1.0 / temp;
            secants[i] = (1.0 / pair[1].1 - y) / h;
            pieces[i] = Piece {
                x,
                h,
                y,
                ..Default::default()
            };
            if i > 0 {
                let left = pieces[i - 1].h;
                let (c, d) = reduced[i - 1];
                let pivot = 2.0 * (left + h) - h * c;
                let rhs = 3.0 * (h * secants[i - 1] + left * secants[i]);
                reduced[i] = (left / pivot, (rhs - h * d) / pivot);
            }
        }
        for i in (0..count).rev() {
            let (c, d) = reduced[i];
            slopes[i] = d - c * slopes[i + 1];
            let p = &mut pieces[i];
            p.a = slopes[i];
            p.b = (3.0 * secants[i] - 2.0 * p.a - slopes[i + 1]) / p.h;
            p.c = (p.a + slopes[i + 1] - 2.0 * secants[i]) / (p.h * p.h);
        }
        Self {
            top,
            radius,
            span,
            temperature,
            pieces,
            count,
        }
    }
    pub fn evaluate(&self, height: f64, mass: f64, g: f64) -> (f64, f64) {
        let x = geo(height, self.top, self.radius) / self.span;
        let mut integral = 0.0;
        for (i, p) in self.pieces[..self.count].iter().enumerate() {
            let last = i + 1 == self.count;
            let d = if last { x - p.x } else { (x - p.x).min(p.h) };
            integral += d * (p.y + d * (p.a / 2.0 + d * (p.b / 3.0 + d * p.c / 4.0)));
            if last || x <= p.x + p.h {
                let y = p.y + d * (p.a + d * (p.b + d * p.c));
                let gravity = g / (1.0 + self.top / self.radius).powf(2.0);
                let exponent = (mass * gravity * self.span * integral / 831.4).min(50.0);
                return (1.0 / y, self.temperature * y * (-exponent).exp());
            }
        }
        unreachable!()
    }
}
