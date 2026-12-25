// Position-only counterpart of PackedTimeline, EarthOrientation and AnchorSampler.
// Keep the grouping of floating point operations identical to the reference.
use super::{dot, norm, scale, V};
use std::f64::consts::{PI, TAU};
type Matrix = [V; 3];
const AS2R: f64 = PI / 648000.0;
// Rows are byte arrays, never aligned f64 references. A BEAM sub-binary
// can start on any byte. Construction checks global ordering in Elixir.
struct Rows<'a, const N: usize>(&'a [[[u8; 8]; N]]);
impl<'a, const N: usize> Rows<'a, N> {
    fn new(bytes: &'a [u8], min: usize) -> Option<Self> {
        let (words, tail) = bytes.as_chunks::<8>();
        let (rows, rest) = words.as_chunks::<N>();
        (tail.is_empty() && rest.is_empty() && (min..=100_000).contains(&rows.len()))
            .then_some(Self(rows))
    }
    fn time(&self, i: usize) -> f64 {
        f64::from_ne_bytes(self.0[i][0])
    }
    fn row(&self, i: usize) -> Option<[f64; N]> {
        let row = self.0.get(i)?.map(f64::from_ne_bytes);
        row.iter().all(|x| x.is_finite()).then_some(row)
    }
    fn preceding(&self, t: f64) -> Option<usize> {
        let i = self
            .0
            .partition_point(|r| f64::from_ne_bytes(r[0]) <= t)
            .checked_sub(1)?;
        let end = if i + 1 == self.0.len() {
            t == self.time(i)
        } else {
            t < self.time(i + 1)
        };
        (end && self.time(i) <= t).then_some(i)
    }
}
#[derive(Clone, Copy)]
pub enum Reconstruction {
    Zonal(f64, f64),
    Cubic,
}
impl Reconstruction {
    pub fn new(spec: (u8, f64, f64)) -> Option<Self> {
        match spec {
            (0, mu, zonal) if mu.is_finite() && mu > 0. && zonal.is_finite() => {
                Some(Self::Zonal(mu, zonal))
            }
            (1, 0., 0.) => Some(Self::Cubic),
            _ => None,
        }
    }

    #[inline]
    pub fn position(
        self,
        a: [f64; 7],
        t: f64,
        next: impl FnOnce() -> Option<[f64; 7]>,
    ) -> Option<V> {
        let dt = t - a[0];
        match self {
            Self::Zonal(mu, zonal) => Some(orbital_j2::position(
                [a[1], a[2], a[3]],
                [a[4], a[5], a[6]],
                dt,
                mu,
                zonal,
            )),
            Self::Cubic if dt == 0. => Some([a[1], a[2], a[3]]),
            Self::Cubic => {
                let b = next()?;
                let h = b[0] - a[0];
                if !(dt > 0. && dt <= h && h.is_finite()) {
                    return None;
                }
                let u = dt / h;
                let f = 1. - u;
                Some(std::array::from_fn(|i| {
                    let j = i + 1;
                    a[j] + (b[j] - a[j]) * u * u * (3. - 2. * u)
                        + h * u * f * (f * a[j + 3] - u * b[j + 3])
                }))
            }
        }
    }
}

pub struct Source<'a> {
    header: [f64; 12],
    cip: Rows<'a, 3>,
    corrections: Option<([f64; 2], Rows<'a, 3>)>,
    sun: Rows<'a, 4>,
    days: Rows<'a, 10>,
    anchors: Rows<'a, 7>,
    step: f64,
    model: Reconstruction,
}
impl<'a> Source<'a> {
    pub fn new(
        version: u32,
        [h, c, s, d]: [&'a [u8]; 4],
        anchors: &'a [u8],
        step: f64,
        model: (u8, f64, f64),
    ) -> Option<Self> {
        if version != 1 || h.len() < 96 || !step.is_finite() || step <= 0. {
            return None;
        }
        let (h, extra) = h.split_at(96);
        let header = Rows::new(h, 1)?.row(0)?;
        let corrections = if extra.is_empty() {
            None
        } else {
            let (meta, data) = extra.split_at_checked(16)?;
            let grid: [f64; 2] = Rows::new(meta, 1)?.row(0)?;
            if grid[1] <= 0. {
                return None;
            }
            Some((grid, Rows::new(data, 6)?))
        };
        if header[2] <= 0. || header[0] > header[1] {
            return None;
        }
        Some(Self {
            header,
            corrections,
            cip: Rows::new(c, 6)?,
            sun: Rows::new(s, 2)?,
            days: Rows::new(d, 1)?,
            anchors: Rows::new(anchors, 2)?,
            step,
            model: Reconstruction::new(model)?,
        })
    }
    pub fn anchor_count(&self) -> usize {
        self.anchors.0.len()
    }
    pub fn anchor(&self, i: usize) -> Option<[f64; 7]> {
        let row = self.anchors.row(i)?;
        if i + 1 < self.anchor_count() {
            let gap = self.anchors.time(i + 1) - row[0];
            if !(gap > 0. && gap <= self.step) {
                return None;
            }
        }
        Some(row)
    }
}
pub fn rotate(m: Matrix, v: V) -> V {
    m.map(|row| dot(row, v))
}
fn mul(a: Matrix, b: Matrix) -> Matrix {
    let cols = std::array::from_fn(|i| b.map(|r| r[i]));
    a.map(|r| rotate(cols, r))
}
// Keep sin and cos separate as in the BEAM. LLVM's combined sincos
// can round differently on arm64, changing the last bit of a margin.
fn rz(t: f64) -> Matrix {
    let c = t.cos();
    let s = std::hint::black_box(t).sin();
    [[c, s, 0.], [-s, c, 0.], [0., 0., 1.]]
}
fn polar(x: f64, y: f64, sp: f64) -> Matrix {
    let rx = [
        [1., 0., 0.],
        [0., y.cos(), std::hint::black_box(y).sin()],
        [0., -std::hint::black_box(y).sin(), y.cos()],
    ];
    let ry = [
        [x.cos(), 0., -std::hint::black_box(x).sin()],
        [0., 1., 0.],
        [std::hint::black_box(x).sin(), 0., x.cos()],
    ];
    mul(mul(rx, ry), rz(sp))
}
fn era(t: f64, dut: f64) -> f64 {
    let day = (t / 86400.).floor();
    let f = (t - day * 86400. + dut) / 86400. + 0.5;
    let days = day - 0.5 + f;
    let angle = (TAU * (0.5 + f % 1. + 0.7790572732640 + 0.00273781191135448 * days)) % TAU;
    if angle < 0. {
        angle + TAU
    } else {
        angle
    }
}
fn tai(d: &[f64; 10]) -> f64 {
    d[0] + d[1]
}
impl Source<'_> {
    pub fn first(&self) -> f64 {
        self.anchors.time(0)
    }
    pub fn last(&self) -> f64 {
        self.anchors.time(self.anchor_count() - 1)
    }
    pub fn sun_position(&self, t: f64) -> Option<V> {
        let i = self.sun.preceding(t)?;
        let a = self.sun.row(i)?;
        if t == a[0] {
            return Some([a[1], a[2], a[3]]);
        }
        let b = self.sun.row(i + 1)?;
        let f = (t - a[0]) / (b[0] - a[0]);
        Some(std::array::from_fn(|k| a[k + 1] * (1. - f) + b[k + 1] * f))
    }
    pub fn sun_at(&self, t: f64) -> Option<V> {
        let v = self.sun_position(t)?;
        let unit = scale(v, 1. / norm(v));
        Some(scale(unit, 1. / norm(unit)))
    }
    fn pole(&self, tt: f64) -> Option<V> {
        let [first, last, step, ..] = self.header;
        if tt < first || tt > last {
            return None;
        }
        Self::interpolate(&self.cip, tt, first, step)
    }
    fn interpolate(rows: &Rows<'_, 3>, tt: f64, first: f64, step: f64) -> Option<V> {
        let u = (tt - first) / step;
        if u < 0. {
            return None;
        }
        let k = u.floor() as usize;
        let f = u - u.floor();
        let w = [
            -(f + 1.) * f * (f - 1.) * (f - 2.) * (f - 3.) / 120.,
            (f + 2.) * f * (f - 1.) * (f - 2.) * (f - 3.) / 24.,
            -(f + 2.) * (f + 1.) * (f - 1.) * (f - 2.) * (f - 3.) / 12.,
            (f + 2.) * (f + 1.) * f * (f - 2.) * (f - 3.) / 12.,
            -(f + 2.) * (f + 1.) * f * (f - 1.) * (f - 3.) / 24.,
            (f + 2.) * (f + 1.) * f * (f - 1.) * (f - 2.) / 120.,
        ];
        let knots = rows.0.get(k..k.checked_add(6)?)?;
        Some(std::array::from_fn(|j| {
            knots
                .iter()
                .zip(w)
                .fold(0., |sum, (r, v)| sum + v * f64::from_ne_bytes(r[j]))
        }))
    }
    pub fn orientation(&self, t: f64) -> Option<Matrix> {
        let i = self.days.preceding(t)?;
        let a = self.days.row(i)?;
        let time = t + a[1];
        let tt = time + 32.184;
        let [ut, xp, yp, dx, dy] = if time == tai(&a) {
            [a[2], a[3], a[4], a[5], a[6]]
        } else {
            let b = self.days.row(i + 1)?;
            let x = time - tai(&a);
            let v = tai(&b) - tai(&a);
            if v <= 0. {
                return None;
            }
            let f = x / v;
            let weights = if i > 0 && i + 2 < self.days.0.len() {
                let prev = self.days.row(i - 1)?;
                let next = self.days.row(i + 2)?;
                let u = tai(&prev) - tai(&a);
                let z = tai(&next) - tai(&a);
                if !(u < 0. && z > v) {
                    return None;
                }
                Some((
                    prev,
                    next,
                    [
                        x * (x - v) * (x - z) / (u * (u - v) * (u - z)),
                        (x - u) * (x - v) * (x - z) / (-u * v * z),
                        (x - u) * x * (x - z) / ((v - u) * v * (v - z)),
                        (x - u) * x * (x - v) / ((z - u) * z * (z - v)),
                    ],
                ))
            } else {
                None
            };
            std::array::from_fn(|j| {
                let k = j + 2;
                match weights {
                    Some((prev, next, w)) if a[[7, 8, 8, 9, 9][j]] == 1. => {
                        w[0] * prev[k] + w[1] * a[k] + w[2] * b[k] + w[3] * next[k]
                    }
                    _ => a[k] + f * (b[k] - a[k]),
                }
            })
        };
        let [cx, cy, cu] = match &self.corrections {
            Some(([first, h], rows)) => Self::interpolate(rows, tt, *first, *h)?,
            None => [0.; 3],
        };
        let xp = xp + cx;
        let yp = yp + cy;
        let dut = ut + a[1] + cu;
        if dut.abs() >= 0.9 {
            return None;
        }
        let [x, y, s] = self.pole(tt)?;
        let x = x + dx * (AS2R / 1000.);
        let y = y + dy * (AS2R / 1000.);
        let q = 1. / (1. + (1. - x * x - y * y).sqrt());
        let celestial = mul(
            rz(-s),
            [
                [1. - q * x * x, -q * x * y, -x],
                [-q * x * y, 1. - q * y * y, -y],
                [x, y, 1. - q * (x * x + y * y)],
            ],
        );
        let w = polar(-xp * AS2R, -yp * AS2R, -47e-6 * AS2R * (tt / 3155760000.));
        let bias = std::array::from_fn(|j| std::array::from_fn(|k| self.header[3 + 3 * j + k]));
        let m = mul(w, mul(mul(rz(era(t, dut)), celestial), bias));
        m.iter().flatten().all(|x| x.is_finite()).then_some(m)
    }
    pub fn position(&self, t: f64) -> Option<V> {
        let i = self.anchors.preceding(t)?;
        let a = self.anchor(i)?;
        self.model.position(a, t, || self.anchors.row(i + 1))
    }
    pub fn state(&self, t: f64) -> Option<(V, [u8; 128])> {
        let r = self.position(t)?;
        let m = self.orientation(t)?;
        let sun = self.sun_at(t)?;
        let mut out = [0; 128];
        for (b, n) in out.as_chunks_mut::<8>().0.iter_mut().zip(
            rotate(m, r)
                .into_iter()
                .chain(rotate(m, sun))
                .chain([t])
                .chain(m.into_iter().flatten()),
        ) {
            if !n.is_finite() {
                return None;
            }
            b.copy_from_slice(&n.to_be_bytes());
        }
        Some((r, out))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn bytes(values: &[f64]) -> Vec<u8> {
        values.iter().flat_map(|x| x.to_ne_bytes()).collect()
    }

    #[test]
    fn borrowed_rows_accept_unaligned_data_and_reject_bad_layouts() {
        let mut storage = vec![0];
        storage.extend(bytes(&[
            0., 7000., 0., 0., 0., 7., 0., 30., 7000., 210., 0., 0., 7., 0.,
        ]));
        let env: [&[u8]; 4] = [&[1; 96], &[0; 144], &[0; 64], &[0; 160]];
        let make = |version, range: std::ops::Range<usize>, step| {
            Source::new(version, env, &storage[range], step, (0, 398600., 0.))
        };
        assert!(make(2, 1..113, 30.).is_none());
        assert!(make(1, 1..112, 30.).is_none());
        assert!(make(1, 0..113, 30.).is_none());
        assert!(make(1, 1..113, 29.).unwrap().position(1.).is_none());
        let source = make(1, 1..113, 30.).unwrap();
        assert_eq!(source.position(0.), Some([7000., 0., 0.]));
        assert_eq!(source.position(30.), Some([7000., 210., 0.]));
        assert!(source.position(f64::NAN).is_none());
    }

    #[test]
    fn interpolation_rejects_an_invalid_outer_stencil() {
        let mut days = [0.; 40];
        for i in 0..4 {
            days[i * 10] = i as f64;
        }
        days[1] = 5.;
        let data = bytes(&days);
        let mut header = [0.; 12];
        header[1] = 100.;
        header[2] = 100.;
        let h = bytes(&header);
        let source = Source::new(
            1,
            [&h, &[0; 144], &[0; 64], &data],
            &[0; 112],
            30.,
            (0, 398600., 0.),
        )
        .unwrap();
        assert!(source.orientation(1.5).is_none());
        assert!(Rows::<2>::new(&bytes(&[0., f64::INFINITY]), 1)
            .unwrap()
            .row(0)
            .is_none());
    }
}
