// PT-11B TRARA. At fixed energy, two neighboring L strings are
// polylines in scaled (B/B0 - 1, log10 J). Connect them along rays
// through the origin. Precompute the merged breakpoints for each pair.
struct Knot {
    x: f64,
    y: f64,
    dx: f64,
}
struct Row {
    l: f64,
    peak: f64,
    knots: Vec<Knot>,
}
struct Ray {
    x: f64,
    delta: f64,
    slope: f64,
}
struct Strip {
    upper: f64,
    l: f64,
    width: f64,
    peak: f64,
    rise: f64,
    rays: Vec<Ray>,
}
impl Strip {
    fn new(a: &Row, b: &Row) -> Self {
        let mut rays = Vec::new();
        let (mut i, mut j) = (0, 0);
        while (i < a.knots.len() || a.knots.is_empty()) && (j < b.knots.len() || b.knots.is_empty())
        {
            let left = a.knots.get(i);
            let right = b.knots.get(j);
            let first = match (left, right) {
                (Some(p), Some(q)) => p.y * q.x >= q.y * p.x,
                (None, None) => break,
                _ => left.is_some(),
            };
            let (p, other) = if first {
                i += 1;
                (left.unwrap(), right)
            } else {
                j += 1;
                (right.unwrap(), left)
            };
            let slope = p.y / p.x;
            let intercept = other.map_or(0., |q| (q.x + q.y * q.dx) / (1. + slope * q.dx));
            let (x, end) = if first {
                (p.x, intercept)
            } else {
                (intercept, p.x)
            };
            rays.push(Ray {
                x,
                delta: end - x,
                slope,
            });
            if slope <= 0. {
                break;
            }
        }
        Self {
            upper: b.l,
            l: a.l,
            width: b.l - a.l,
            peak: a.peak,
            rise: b.peak - a.peak,
            rays,
        }
    }
    fn log(&self, l: f64, b: f64) -> f64 {
        let t = (l - self.l) / self.width;
        let pos = |r: &Ray| r.x + t * r.delta;
        let i = self.rays.partition_point(|r| pos(r) < b);
        let Some(ray) = self.rays.get(i) else {
            return 0.;
        };
        let (x, y) = if i == 0 {
            (0., self.peak + t * self.rise)
        } else {
            let r = &self.rays[i - 1];
            let x = pos(r);
            (x, x * r.slope)
        };
        let end = pos(ray);
        if end - x < 1e-10 {
            return 0.;
        }
        (y + (b - x) / (end - x) * (end * ray.slope - y)).max(0.)
    }
}
struct Plane {
    energy: f64,
    strips: Vec<Strip>,
}
impl Plane {
    fn log(&self, l: f64, b: f64) -> f64 {
        let i = self.strips.partition_point(|s| s.upper <= l);
        if i == self.strips.len() || l < self.strips[i].l {
            return 0.;
        }
        self.strips[i].log(l, b)
    }
}
pub struct Map {
    planes: Vec<Plane>,
    ls: f64,
    bs: f64,
    fs: f64,
    range: (f64, f64),
}
pub struct Grid {
    points: Vec<([f64; 3], [usize; 3])>,
}
impl Map {
    pub fn parse(text: &str, kind: u32, year: u32) -> Option<Self> {
        let mut words = Vec::new();
        for line in text.lines() {
            for chunk in line.as_bytes().get(1..)?.chunks(6) {
                let s = std::str::from_utf8(chunk).ok()?.trim();
                if !s.is_empty() {
                    words.push(s.parse::<u32>().ok()?);
                }
            }
        }
        let &[id, div, epoch, es, ls, bs, fs, len] = words.get(..8)? else {
            return None;
        };
        let mut data = &words[8..];
        if kind != id
            || year != epoch
            || len as usize != data.len()
            || [div, es, ls, bs, fs].contains(&0)
            || fs < div
        {
            return None;
        }
        let step = (fs / div) as f64;
        let mut planes = vec![];
        let (mut low, mut high) = (f64::INFINITY, 0f64);
        while *data.first()? > 0 {
            let n = data[0] as usize;
            let mut block = data.get(2..n)?;
            let energy = data[1] as f64 / es as f64;
            if energy <= planes.last().map_or(0., |p: &Plane| p.energy) {
                return None;
            }
            data = &data[n..];
            let mut rows = Vec::new();
            while !block.is_empty() {
                let size = block[0] as usize;
                let increments = block.get(3..size)?;
                let l = block[1] as f64;
                let peak = block[2] as f64;
                if peak > 300. * fs as f64 || increments.first() == Some(&0) {
                    return None;
                }
                let mut x = 0.;
                let knots = increments
                    .iter()
                    .enumerate()
                    .map(|(i, &d)| {
                        x += d as f64;
                        Knot {
                            x,
                            y: peak - (i + 1) as f64 * step,
                            dx: d as f64 / step,
                        }
                    })
                    .collect();
                rows.push(Row { l, peak, knots });
                block = &block[size..];
            }
            if rows.len() < 2 {
                return None;
            }
            for pair in rows.windows(2) {
                if !pair[0].knots.is_empty() || !pair[1].knots.is_empty() {
                    low = low.min(pair[0].l);
                    high = high.max(pair[1].l);
                }
            }
            // An archive plane contains an L inversion. TRARA stops at the first greater L.
            let mut upper = 0.;
            let mut strips = vec![];
            for r in rows.windows(2) {
                if r[1].l > upper && r[1].l > r[0].l {
                    strips.push(Strip::new(&r[0], &r[1]));
                    upper = r[1].l;
                }
            }
            planes.push(Plane { energy, strips });
        }
        if planes.len() < 2 || planes.len() > 128 || low >= high || data.iter().any(|&v| v != 0) {
            return None;
        }
        Some(Self {
            planes,
            ls: ls as f64,
            bs: bs as f64,
            fs: fs as f64,
            range: (low, high),
        })
    }
    pub fn grid(&self, es: &[f64]) -> Option<Grid> {
        let min = self.planes.first()?.energy;
        let max = self.planes.last()?.energy;
        let mut points = Vec::new();
        for &e in es {
            if !(min..=max).contains(&e) {
                return None;
            }
            let energies = [e, (e - 0.001).max(min), (e + 0.001).min(max)];
            let indices = energies.map(|v| self.planes.partition_point(|p| p.energy < v).max(1));
            points.push((energies, indices));
        }
        Some(Grid { points })
    }
    pub fn sample(
        &self,
        grid: &Grid,
        l: f64,
        ratio: f64,
        mut emit: impl FnMut(f64, f64, u8, u8),
    ) -> u8 {
        let x = (l.min(15.6) * self.ls).floor();
        let b = ((ratio - 1.).max(0.) * self.bs).floor();
        let status = if l <= 0. {
            2
        } else if x < self.range.0 || x >= self.range.1 || l > 15.6 {
            1
        } else {
            0
        };
        let mut cache = [-1.; 128];
        let mut log = |i: usize| {
            if cache[i] < 0. {
                cache[i] = self.planes[i].log(x, b) / self.fs;
            }
            cache[i]
        };
        let mut flux = |e: f64, i: usize| {
            if status != 0 {
                return 0.;
            }
            let missing = i > 1 && log(i) == 0.;
            let mut interpolate = |j: usize| {
                let a = self.planes[j - 1].energy;
                let t = (e - a) / (self.planes[j].energy - a);
                let y = log(j - 1);
                y + (log(j) - y) * t
            };
            let mut y = interpolate(i);
            if missing {
                y = y.min(interpolate(i - 1));
            }
            if y > 0. {
                10f64.powf(y)
            } else {
                0.
            }
        };
        for &([e, a, b], [i, j, k]) in &grid.points {
            let integral = flux(e, i);
            let (left, right) = (flux(a, j), flux(b, k));
            let mut flags = u8::from(integral == 0.);
            let differential = if integral == 0. {
                0.
            } else if left == 0. || right == 0. {
                flags |= 2;
                0.
            } else {
                (left - right) / (b - a)
            };
            if b - a < 0.002 - 1e-12 {
                flags |= 4;
            }
            if differential < 0. {
                flags |= 8;
            }
            emit(integral, differential, flags, status);
        }
        status
    }
}
