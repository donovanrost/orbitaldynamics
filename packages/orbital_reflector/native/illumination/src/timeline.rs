// Position-only counterpart of PackedTimeline, EarthOrientation and J2Sampler.
// Keep the grouping of floating point operations identical to the reference.
use super::{dot, norm, scale, V};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary, ResourceArc};
use std::f64::consts::{PI, TAU};
type Matrix = [V; 3];
const AS2R: f64 = PI / 648000.0;
#[cfg_attr(test, derive(Default))]
pub struct Source {
    header: [f64; 12],
    cip: Vec<V>,
    sun: Vec<[f64; 4]>,
    days: Vec<[f64; 10]>,
    pub(super) anchors: Vec<[f64; 7]>,
    gravity: (f64, f64),
}
#[rustler::resource_impl]
impl rustler::Resource for Source {}
fn rows<const N: usize>(bytes: &[u8]) -> NifResult<Vec<[f64; N]>> {
    if bytes.is_empty() || !bytes.len().is_multiple_of(N * 8) || bytes.len() > N * 8 * 100_000 {
        return Err(Error::BadArg);
    }
    let rows: Vec<[f64; N]> = bytes
        .chunks_exact(8 * N)
        .map(|r| {
            std::array::from_fn(|i| f64::from_ne_bytes(r[i * 8..i * 8 + 8].try_into().unwrap()))
        })
        .collect();
    if rows.iter().flatten().all(|x| x.is_finite()) {
        Ok(rows)
    } else {
        Err(Error::BadArg)
    }
}
#[rustler::nif(schedule = "DirtyCpu")]
fn prepare(
    data: (Binary, Binary, Binary, Binary),
    anchors: Binary,
    gravity: (f64, f64),
) -> NifResult<ResourceArc<Source>> {
    let (h, c, s, d) = data;
    if h.len() != 96 {
        return Err(Error::BadArg);
    }
    let source = Source {
        header: rows(&h)?[0],
        cip: rows(&c)?,
        sun: rows(&s)?,
        days: rows(&d)?,
        anchors: rows(&anchors)?,
        gravity,
    };
    if source.header[2] <= 0.0 || source.anchors.windows(2).any(|p| p[0][0] >= p[1][0]) {
        return Err(Error::BadArg);
    }
    Ok(ResourceArc::new(source))
}
pub(super) fn rotate(m: Matrix, v: V) -> V {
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
fn preceding<const N: usize>(table: &[[f64; N]], t: f64) -> Option<usize> {
    if t > table.last()?[0] {
        return None;
    }
    table.partition_point(|r| r[0] <= t).checked_sub(1)
}
impl Source {
    pub fn first(&self) -> f64 {
        self.anchors[0][0]
    }
    pub fn last(&self) -> f64 {
        self.anchors.last().unwrap()[0]
    }
    pub(super) fn sun_position(&self, t: f64) -> Option<V> {
        let i = preceding(&self.sun, t)?;
        let a = self.sun[i];
        let v = if t == a[0] {
            [a[1], a[2], a[3]]
        } else {
            let b = self.sun.get(i + 1)?;
            let f = (t - a[0]) / (b[0] - a[0]);
            std::array::from_fn(|k| a[k + 1] * (1. - f) + b[k + 1] * f)
        };
        Some(v)
    }
    pub(super) fn sun_at(&self, t: f64) -> Option<V> {
        let v = self.sun_position(t)?;
        let unit = scale(v, 1. / norm(v));
        Some(scale(unit, 1. / norm(unit)))
    }
    fn pole(&self, tt: f64) -> Option<V> {
        let [first, last, step, ..] = self.header;
        if tt < first || tt > last {
            return None;
        }
        let u = (tt - first) / step;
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
        let knots = self.cip.get(k..k.checked_add(6)?)?;
        Some(std::array::from_fn(|j| {
            knots.iter().zip(w).fold(0., |sum, (r, v)| sum + v * r[j])
        }))
    }
    pub(super) fn orientation(&self, t: f64) -> Option<Matrix> {
        let i = preceding(&self.days, t)?;
        let a = self.days[i];
        let time = t + a[1];
        let tt = time + 32.184;
        let [ut, xp, yp, dx, dy] = if time == tai(&a) {
            [a[2], a[3], a[4], a[5], a[6]]
        } else {
            let b = self.days.get(i + 1)?;
            let x = time - tai(&a);
            let v = tai(b) - tai(&a);
            let f = x / v;
            let weights = if i > 0 && i + 2 < self.days.len() {
                let u = tai(&self.days[i - 1]) - tai(&a);
                let z = tai(&self.days[i + 2]) - tai(&a);
                Some([
                    x * (x - v) * (x - z) / (u * (u - v) * (u - z)),
                    (x - u) * (x - v) * (x - z) / (-u * v * z),
                    (x - u) * x * (x - z) / ((v - u) * v * (v - z)),
                    (x - u) * x * (x - v) / ((z - u) * z * (z - v)),
                ])
            } else {
                None
            };
            std::array::from_fn(|j| {
                let k = j + 2;
                match weights {
                    Some(w) if a[[7, 8, 8, 9, 9][j]] == 1. => {
                        w[0] * self.days[i - 1][k]
                            + w[1] * a[k]
                            + w[2] * b[k]
                            + w[3] * self.days[i + 2][k]
                    }
                    _ => a[k] + f * (b[k] - a[k]),
                }
            })
        };
        let dut = ut + a[1];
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
        Some(mul(w, mul(mul(rz(era(t, dut)), celestial), bias)))
    }
    pub(super) fn position(&self, t: f64) -> Option<V> {
        let a = self.anchors[preceding(&self.anchors, t)?];
        Some(orbital_j2::position(
            [a[1], a[2], a[3]],
            [a[4], a[5], a[6]],
            t - a[0],
            self.gravity.0,
            self.gravity.1,
        ))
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
#[rustler::nif(schedule = "DirtyCpu")]
fn states<'a>(env: Env<'a>, src: ResourceArc<Source>, times: Binary<'a>) -> NifResult<Binary<'a>> {
    if times.len() > 4096 * 8 {
        return Err(Error::BadArg);
    }
    let epochs = rows::<1>(&times)?;
    let mut out = OwnedBinary::new(epochs.len() * 152).ok_or(Error::BadArg)?;
    for (row, [t]) in out.as_chunks_mut::<152>().0.iter_mut().zip(epochs) {
        let (position, data) = src.state(t).ok_or(Error::BadArg)?;
        for (b, n) in row[..24].as_chunks_mut::<8>().0.iter_mut().zip(position) {
            b.copy_from_slice(&n.to_be_bytes())
        }
        row[24..].copy_from_slice(&data);
    }
    Ok(out.release(env))
}
